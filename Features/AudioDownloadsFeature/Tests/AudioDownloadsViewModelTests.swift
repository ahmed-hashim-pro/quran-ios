import AnalyticsFake
import BatchDownloader
import BatchDownloaderFake
import QuranAudio
import QuranKit
import ReciterService
import ReciterServiceFake
import SystemDependenciesFake
import XCTest
@testable import AudioDownloadsFeature
@testable import QuranAudioKit

@MainActor
final class AudioDownloadsViewModelTests: XCTestCase {
    // MARK: Internal

    override func setUp() async throws {
        try await super.setUp()
        (downloadManager, _) = await downloads.makeDownloader()
        downloader = QuranAudioDownloader(baseURL: baseURL, downloader: downloadManager)
    }

    override func tearDown() async throws {
        await downloader.cancelAllAudioDownloads()
        try? FileManager.default.removeItem(at: reciter.localFolder().url)
        try await super.tearDown()
    }

    func test_downloadingAReciterAlreadyOnThePhone_endsAtOnce() async throws {
        let sut = viewModel()
        let started = Task { await sut.start() }
        defer { started.cancel() }
        try await eventually { !sut.items.isEmpty }
        try FileManager.default.createDirectory(at: reciter.localFolder().url, withIntermediateDirectories: true)
        for sura in Quran.hafsMadani1405.suras {
            try Data("audio".utf8).write(to: reciter.localURL(sura: sura).url)
        }
        try Data("timing".utf8).write(to: XCTUnwrap(reciter.localZipPath).url)

        await sut.startDownloading(reciter)

        try await eventually { sut.items.first?.progress == .notDownloading }
    }

    func test_cancellingAReciter_cancelsEveryDownloadOfTheirs() async throws {
        for sura in Quran.hafsMadani1405.suras[1 ... 3] {
            let request = DownloadRequest(url: reciter.remoteURL(sura: sura), destination: reciter.localURL(sura: sura))
            _ = try await downloadManager.download(DownloadBatchRequest(requests: [request]))
        }
        let other = DownloadRequest(
            url: URL(validURL: "https://example.com/other/001.mp3"),
            destination: Reciter.audioFiles.appendingPathComponent("audio_downloads_other/001.mp3", isDirectory: false)
        )
        _ = try await downloadManager.download(DownloadBatchRequest(requests: [other]))
        let sut = viewModel()

        await sut.cancelDownloading(reciter)

        let running = await downloader.runningAudioDownloads()
        XCTAssertEqual(running.map(\.requests), [[other]])
    }

    func test_deletingAReciter_cancelsTheirDownloadsFirst() async throws {
        for sura in Quran.hafsMadani1405.suras[1 ... 3] {
            let request = DownloadRequest(url: reciter.remoteURL(sura: sura), destination: reciter.localURL(sura: sura))
            _ = try await downloadManager.download(DownloadBatchRequest(requests: [request]))
        }
        let sut = viewModel()

        await sut.deleteReciterFiles(reciter)?()

        let running = await downloader.runningAudioDownloads()
        XCTAssertTrue(running.isEmpty)
    }

    // MARK: Private

    private let downloads = BatchDownloaderFake.makeContext()
    private var downloadManager: DownloadManager!
    private var downloader: QuranAudioDownloader!
    private let baseURL = URL(string: "https://example.com/")!
    private let reciter = Reciter(
        id: 9002, nameKey: "test", directory: "audio_downloads_test", audioURL: URL(string: "https://example.com/test/")!,
        audioType: .gapless(databaseName: "timing"), hasGaplessAlternative: false, category: .arabic
    )

    private func viewModel() -> AudioDownloadsViewModel {
        let bundle = SystemBundleFake()
        bundle.arrays["reciters.plist"] = [reciter.toPlistDictionary()] as NSArray
        return AudioDownloadsViewModel(
            analytics: AnalyticsLibrarySpy(),
            deleter: ReciterAudioDeleter(),
            ayahsDownloader: downloader,
            sizeInfoRetriever: ReciterSizeInfoRetriever(baseURL: baseURL),
            recitersRetriever: ReciterDataRetriever(bundle: bundle)
        )
    }

    private func eventually(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition() {
            guard Date() < deadline else {
                return XCTFail("Condition not met in 5 s", file: file, line: line)
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
