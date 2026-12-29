//
//  DownloadManager.swift
//  Quran
//
//  Created by Mohamed Afifi on 5/14/16.
//
//  Quran for iOS is a Quran reading application for iOS.
//  Copyright (C) 2017  Quran.com
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//

import Foundation
import NetworkSupport
import SystemDependencies
import VLogging

/// Hears of a batch that failed, whether or not a screen still follows it, as quran_android notifies of each. Not of a cancelled one.
public typealias DownloadFailureHandler = @Sendable (DownloadBatchResponse, Error) -> Void

public final class DownloadManager: Sendable {
    typealias SessionFactory = @Sendable (NetworkSessionDelegate, OperationQueue) -> NetworkSession

    // MARK: Lifecycle

    public convenience init(
        maxSimultaneousDownloads: Int,
        configuration: URLSessionConfiguration,
        downloadsURL: URL,
        onFailure: DownloadFailureHandler? = nil
    ) {
        self.init(
            maxSimultaneousDownloads: maxSimultaneousDownloads,
            sessionFactory: {
                URLSession(
                    configuration: configuration,
                    delegate: NetworkSessionToURLSessionDelegate(networkSessionDelegate: $0),
                    delegateQueue: $1
                )
            },
            persistence: GRDBDownloadsPersistence(fileURL: downloadsURL),
            connection: DefaultNetworkConnection(),
            onFailure: onFailure
        )
    }

    init(
        maxSimultaneousDownloads: Int,
        sessionFactory: @escaping SessionFactory,
        persistence: DownloadsPersistence,
        connection: NetworkConnection,
        fileManager: FileSystem = DefaultFileSystem(),
        onFailure: DownloadFailureHandler? = nil
    ) {
        let dataController = DownloadBatchDataController(
            maxSimultaneousDownloads: maxSimultaneousDownloads,
            persistence: persistence,
            onFailure: onFailure
        )
        self.dataController = dataController
        self.sessionFactory = sessionFactory
        self.connection = connection
        handler = DownloadSessionDelegate(dataController: dataController, fileManager: fileManager)
    }

    // MARK: Public

    public func start() async {
        logger.info("Starting download manager")
        // Load the saved batches before creating the session: a relaunched background session delivers
        // the downloads that finished while the app was terminated as soon as it's created, and they'd
        // be dropped if their batches weren't loaded yet.
        await dataController.loadBatches()
        let session = createSession()
        await dataController.start(with: session)
        logger.info("Download manager started")
    }

    @MainActor
    public func setBackgroundSessionCompletion(_ backgroundSessionCompletion: @MainActor @escaping () -> Void) {
        handler.setBackgroundSessionCompletion(backgroundSessionCompletion)
    }

    public func getOnGoingDownloads() async -> [DownloadBatchResponse] {
        logger.info("getOnGoingDownloads requested")
        let downloads = await dataController.getOnGoingDownloads()
        logger.debug("Found \(downloads.count) ongoing downloads")
        return downloads
    }

    /// Throws at once with no connection, as quran_android does: a background session would wait for one and say nothing.
    public func download(_ batch: DownloadBatchRequest) async throws -> DownloadBatchResponse {
        logger.debug("Requested to download \(batch.requests.map(\.url.absoluteString))")
        if !batch.requests.isEmpty, await !connection.isConnected() {
            throw NetworkError.notConnectedToInternet
        }
        let result = try await dataController.download(batch)
        return result
    }

    public func cancel(downloads: [DownloadBatchResponse]) async {
        guard !downloads.isEmpty else {
            return
        }
        await dataController.cancel(downloads)
    }

    // MARK: Private

    private let sessionFactory: SessionFactory
    private let connection: NetworkConnection
    private nonisolated(unsafe) var session: NetworkSession?
    private let handler: DownloadSessionDelegate
    private let dataController: DownloadBatchDataController

    private func createSession() -> NetworkSession {
        let operationQueue = OperationQueue()
        operationQueue.name = "com.quran.downloads"
        operationQueue.maxConcurrentOperationCount = 1

        let dispatchQueue = DispatchQueue(label: "com.quran.downloads.dispatch")
        operationQueue.underlyingQueue = dispatchQueue

        let session = sessionFactory(handler, operationQueue)
        self.session = session

        return session
    }
}
