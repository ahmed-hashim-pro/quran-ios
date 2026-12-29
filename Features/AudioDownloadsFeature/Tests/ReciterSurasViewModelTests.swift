import BatchDownloader
import BatchDownloaderFake
import NetworkSupportFake
import QuranAudio
import QuranKit
import SystemDependencies
import XCTest
@testable import AudioDownloadsFeature
@testable import QuranAudioKit

@MainActor
final class ReciterSurasViewModelTests: XCTestCase {
    // MARK: Internal

    override func setUp() async throws {
        try await super.setUp()
        (downloadManager, session) = await downloads.makeDownloader()
        downloader = QuranAudioDownloader(baseURL: baseURL, downloader: downloadManager)
    }

    override func tearDown() async throws {
        await downloader.cancelAllAudioDownloads()
        try? FileManager.default.removeItem(at: reciter.localFolder().url)
        try await super.tearDown()
    }

    func test_downloadingASurahAlreadyOnThePhone_marksItDownloadedAtOnce() async throws {
        let kahf = quran.suras[17]
        let file = reciter.localURL(sura: kahf).url
        let arrived = Flag()
        let sut = viewModel { _ in arrived.value }
        let started = Task { await sut.start() }
        defer { started.cancel() }
        try await Task.sleep(nanoseconds: 100_000_000)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("audio".utf8).write(to: file)
        try Data("timing".utf8).write(to: XCTUnwrap(reciter.localZipPath).url)
        arrived.value = true

        await sut.download(kahf)

        try await eventually { sut.items[17].state == .downloaded }
    }

    func test_aBatchOfManySurahsEnding_readsTheFilesAgain() async throws {
        let requests = [quran.suras[1], quran.suras[2]].map {
            DownloadRequest(url: reciter.remoteURL(sura: $0), destination: reciter.localURL(sura: $0))
        }
        _ = try await downloadManager.download(DownloadBatchRequest(requests: requests))
        let arrived = Flag()
        let sut = viewModel { _ in arrived.value }
        let started = Task { await sut.start() }
        defer { started.cancel() }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(sut.downloaded, [])

        arrived.value = true
        await downloader.cancelAllAudioDownloads()

        try await eventually { sut.downloaded.count == quran.suras.count }
    }

    // MARK: Private

    private final class Flag: @unchecked Sendable {
        var value = false
    }

    private let downloads = BatchDownloaderFake.makeContext()
    private var downloadManager: DownloadManager!
    private var session: NetworkSessionFake!
    private var downloader: QuranAudioDownloader!
    private let quran = Quran.hafsMadani1405
    private let baseURL = URL(string: "https://example.com/")!
    private let reciter = Reciter(
        id: 9001, nameKey: "test", directory: "reciter_suras_test", audioURL: URL(string: "https://example.com/test/")!,
        audioType: .gapless(databaseName: "timing"), hasGaplessAlternative: false, category: .arabic
    )

    private func viewModel(_ fileExists: @escaping @Sendable (URL) -> Bool) -> ReciterSurasViewModel {
        ReciterSurasViewModel(
            files: SuraAudioFiles(reciter: reciter, baseURL: baseURL, fileExists: fileExists),
            quran: quran,
            downloader: downloader,
            fileSystem: DefaultFileSystem()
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
