//
//  ReadingResourcesService.swift
//
//
//  Created by Mohamed Afifi on 2023-02-20.
//

import BatchDownloader
import Combine
import CombineSchedulers
import Crashing
import Foundation
import NetworkSupport
import QuranKit
import SystemDependencies
import Utilities
import VLogging

public actor ReadingResourcesService {
    // MARK: Lifecycle

    /// - Parameter removeOtherReadings: Whether loading a reading deletes other readings' downloaded resources.
    ///   Integration tests pass `false` to retain resources while checking multiple mushafs.
    /// - Parameter prepareRetryDelays: The waits before `prepare` tries again after a passing network failure.
    public init(
        fileManager: FileSystem = DefaultFileSystem(),
        zipper: Zipper = DefaultZipper(),
        scheduler: AnySchedulerOf<DispatchQueue> = .main,
        throttleInterval: DispatchQueue.SchedulerTimeType.Stride = .seconds(0.1),
        preferencesObservingStarted: EventObserver? = nil,
        preferenceLoadingCompleted: EventObserver? = nil,
        downloader: DownloadManager,
        remoteResources: ReadingRemoteResources?,
        removeOtherReadings: Bool = true,
        prepareRetryDelays: [TimeInterval] = []
    ) {
        self.prepareRetryDelays = prepareRetryDelays
        self.zipper = zipper
        self.fileManager = fileManager
        self.preferencesObservingStarted = preferencesObservingStarted
        self.preferenceLoadingCompleted = preferenceLoadingCompleted
        self.remoteResources = remoteResources
        self.removeOtherReadings = removeOtherReadings
        self.downloader = ReadingResourceDownloader(downloader: downloader, remoteResources: remoteResources)
        self.scheduler = scheduler
        self.throttleInterval = throttleInterval
    }

    // MARK: Public

    public enum ResourceStatus: Equatable {
        case downloading(progress: Double)
        case ready
        case error(NSError)
    }

    public nonisolated var publisher: AnyPublisher<ResourceStatus, Never> {
        let base = subject.compactMap { $0 }
        guard throttleInterval > .zero else {
            return base.eraseToAnyPublisher()
        }
        // It helps slow down download progress a little, otherwise the UI may keep rendering progress after the download completes.
        return base
            .throttle(for: throttleInterval, scheduler: scheduler, latest: true)
            .eraseToAnyPublisher()
    }

    public func startLoadingResources() {
        let initialReading = preferences.reading
        readingsTask = Task { [weak self] in
            guard let readings = self?.preferences.$reading.prepend(initialReading).values() else {
                return
            }
            await self?.preferencesObservingStarted?()
            for await reading in readings {
                guard !Task.isCancelled else { return }
                await self?.loadResourceInAsyncTask(reading)
            }
        }
        .asCancellableTask()
    }

    /// Stops observing preferences and cancels this service's current loading task.
    /// Integration tests stop the hosted app's loader before using their own loader with cleanup disabled,
    /// preventing the app's loader from deleting resources as tests switch readings.
    public func stopLoadingResources() {
        readingsTask = nil
        readingTask = nil
    }

    public func retry() async {
        loadResourceInAsyncTask(preferences.reading)
    }

    /// Downloads and unzips a reading without making it the current one, so the app can switch
    /// once its pages are on the phone. Returns at once for a bundled or downloaded reading.
    /// A second call for a reading being prepared joins the first, and a call after a failure goes on from where it stopped.
    public func prepare(_ reading: Reading, onProgressChange: @Sendable @escaping (Double) -> Void) async throws {
        if var running = preparing[reading] {
            running.listeners.append(onProgressChange)
            preparing[reading] = running
            onProgressChange(running.progress)
            return try await running.task.value
        }
        guard let remoteResource = remoteResources?.resource(for: reading),
              !remoteResource.hasSuccessFile(fileSystem: fileManager),
              !recoverDownloadedResourceIfNeeded(remoteResource)
        else {
            return
        }
        let task = Task {
            defer { preparing[reading] = nil }
            try await downloadAndUnzip(reading, remoteResource)
        }
        preparing[reading] = Preparing(task: task, listeners: [onProgressChange])
        try await task.value
    }

    /// Whether the reading is on its way: `prepare` is at work or waiting to try again, or a download from the
    /// app's last run goes on or has ended, which `prepare` then finishes.
    public func isPreparing(_ reading: Reading) async -> Bool {
        if preparing[reading] != nil {
            return true
        }
        guard let resource = remoteResources?.resource(for: reading), !resource.hasSuccessFile(fileSystem: fileManager) else {
            return false
        }
        if fileManager.fileExists(at: resource.zipFile) {
            return true
        }
        return await downloader.isDownloading(reading)
    }

    /// Stops a download that `prepare` started, for everyone waiting for it.
    public func cancelPreparing(_ reading: Reading) async {
        preparing[reading]?.task.cancel()
        await downloader.cancelDownload(of: reading)
    }

    // MARK: Internal

    let preferenceLoadingCompleted: EventObserver?
    let preferencesObservingStarted: EventObserver?

    // MARK: Private

    private struct Preparing {
        let task: Task<Void, Error>
        var listeners: [@Sendable (Double) -> Void]
        var progress = 0.0
    }

    private var preparing: [Reading: Preparing] = [:]
    private let prepareRetryDelays: [TimeInterval]

    private nonisolated let preferences = ReadingPreferences.shared

    private var readingTask: CancellableTask?
    private var readingsTask: CancellableTask?

    private nonisolated let subject = CurrentValueSubject<ResourceStatus?, Never>(nil)
    private let scheduler: AnySchedulerOf<DispatchQueue>
    private let throttleInterval: DispatchQueue.SchedulerTimeType.Stride
    private let zipper: Zipper
    private let fileManager: FileSystem
    private let downloader: ReadingResourceDownloader
    private let remoteResources: ReadingRemoteResources?
    private let removeOtherReadings: Bool

    private func downloadAndUnzip(_ reading: Reading, _ remoteResource: RemoteResource) async throws {
        // A whole file is there when its download ended with the app closed.
        if fileManager.fileExists(at: remoteResource.zipFile), (try? unzipFileIfNeeded(remoteResource)) != nil {
            return
        }
        removeDownloadedResource(for: reading, keepingResumeData: true)
        var delays = prepareRetryDelays[...]
        while true {
            do {
                try await downloader.download(reading) { progress in
                    Task { await self.prepared(reading, progress) }
                }
                break
            } catch {
                guard (error as? NetworkError)?.mayPass == true, let delay = delays.popFirst() else {
                    throw error
                }
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
        try unzipFileIfNeeded(remoteResource)
    }

    private func prepared(_ reading: Reading, _ progress: Double) {
        guard var running = preparing[reading], progress > running.progress else {
            return
        }
        running.progress = progress
        preparing[reading] = running
        running.listeners.forEach { $0(progress) }
    }

    private func loadResourceInAsyncTask(_ reading: Reading) {
        readingTask = Task {
            guard !Task.isCancelled else { return }
            let status = await self.loadResource(of: reading)
            self.send(status, from: reading)
            await self.preferenceLoadingCompleted?()
        }
        .asCancellableTask()
    }

    private func loadResource(of reading: Reading) async -> ResourceStatus {
        if removeOtherReadings {
            removePreviouslyDownloadedResources(exclude: reading)
        }
        await downloader.cancelDownload(exclude: reading)

        logger.info("Resources: Start loading reading resources of: \(reading)")
        guard let remoteResource = remoteResources?.resource(for: reading) else {
            logger.info("Resources: Reading \(reading) is bundled with the app.")
            return .ready
        }

        if remoteResource.hasSuccessFile(fileSystem: fileManager) {
            logger.info("Resources: Reading \(reading) has been downloaded and saved locally before")
            return .ready
        }

        if recoverDownloadedResourceIfNeeded(remoteResource) {
            logger.info("Resources: Reading \(reading) has extracted resources and a previous success marker. Regenerated success marker.")
            return .ready
        }

        removeDownloadedResource(for: reading)

        do {
            // start the download
            try await downloader.download(reading) { progress in
                self.send(.downloading(progress: progress), from: reading)
            }

            // Unzip file after download completes.
            try unzipFileIfNeeded(remoteResource)

            return .ready
        } catch {
            // The downloader and the unzip step record their own failures.
            if error.isCancelled {
                logger.info("Resources: Loading reading \(reading) was cancelled")
            } else {
                logger.error("Resources: Failed to load reading \(reading). Error: \(error)")
            }
            return .error(error as NSError)
        }
    }

    private func recoverDownloadedResourceIfNeeded(_ remoteResource: RemoteResource) -> Bool {
        guard remoteResource.canRecoverSuccessFile(fileSystem: fileManager) else {
            return false
        }

        do {
            try fileManager.writeToFile(at: remoteResource.successFilePath.url, content: "Downloaded")
        } catch {
            crasher.recordError(
                error,
                reason: "Cannot write recovered success marker for '\(remoteResource.successFilePath.url)'"
            )
        }
        return true
    }

    private func unzipFileIfNeeded(_ remoteResource: RemoteResource) throws {
        let zipFile = remoteResource.zipFile.url
        let destination = remoteResource.downloadDestination
            .appendingPathComponent(zipFile.lastPathComponent.stringByDeletingPathExtension, isDirectory: false).url

        // Delete the zip either we were able to download it or not.
        defer { try? fileManager.removeItem(at: zipFile) }

        do {
            try zipper.unzipFile(zipFile, destination: destination, overwrite: true)

            // Write a success file to make it easy to verify if file is downloaded and unzipped successfully.
            try fileManager.writeToFile(at: remoteResource.successFilePath.url, content: "Downloaded")
        } catch {
            crasher.recordError(error, reason: "Cannot unzip file '\(zipFile)' to '\(destination)'")
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    private func removePreviouslyDownloadedResources(exclude reading: Reading) {
        let readings = Reading.allReadings.filter { $0 != reading }
        for reading in readings {
            removeDownloadedResource(for: reading)
        }
    }

    private func removeDownloadedResource(for reading: Reading, keepingResumeData: Bool = false) {
        guard let resource = remoteResources?.resource(for: reading) else {
            return
        }
        let resumePath = DownloadRequest(url: resource.url, destination: resource.zipFile).resumePath
        let resumeData = keepingResumeData ? try? Data(contentsOf: resumePath) : nil
        try? fileManager.removeItem(at: resource.downloadDestination)
        guard let resumeData else {
            return
        }
        try? fileManager.createDirectory(at: resource.downloadDestination, withIntermediateDirectories: true)
        try? resumeData.write(to: resumePath, options: [.atomic])
    }

    private nonisolated func send(_ status: ResourceStatus, from reading: Reading) {
        if preferences.reading != reading {
            return
        }
        subject.send(status)
    }
}

private extension NetworkError {
    /// The connection or the server may be back in a moment; being offline or refused will not pass by itself.
    var mayPass: Bool {
        switch self {
        case .connectionLost, .serverNotReachable: return true
        case .notConnectedToInternet, .internationalRoamingOff, .serverError, .unknown: return false
        }
    }
}
