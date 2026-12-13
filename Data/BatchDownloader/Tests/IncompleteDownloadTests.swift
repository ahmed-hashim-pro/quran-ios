import BatchDownloaderFake
import Foundation
import Utilities
import XCTest
@testable import BatchDownloader

final class IncompleteDownloadTests: XCTestCase {
    func testEmptyBodyNeverTakesTheFinalName() async throws {
        let (destination, finished) = try await download(content: "", declaredLength: nil)

        XCTAssertFalse(finished)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.url.path))
    }

    func testBodyShorterThanPromisedNeverTakesTheFinalName() async throws {
        let (destination, finished) = try await download(content: "12345", declaredLength: 50)

        XCTAssertFalse(finished)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.url.path))
    }

    func testWholeBodyTakesTheFinalName() async throws {
        let (destination, finished) = try await download(content: "12345", declaredLength: 5)

        XCTAssertTrue(finished)
        XCTAssertEqual(try String(contentsOf: destination.url, encoding: .utf8), "12345")
    }

    func testBodyWithNoPromisedLengthStillDownloads() async throws {
        let (destination, finished) = try await download(content: "12345", declaredLength: nil)

        XCTAssertTrue(finished)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.url.path))
    }

    // MARK: Private

    private func download(content: String, declaredLength: Int?) async throws -> (destination: RelativeFilePath, finished: Bool) {
        let context = BatchDownloaderFake.makeContext()
        let (downloader, session) = await context.makeDownloader()
        let destination = context.downloadsURL.appendingPathComponent("audio/001.mp3", isDirectory: false)
        let source = try context.createTextFile(at: UUID().uuidString, content: content)
        do {
            try await context.completeDownload(
                to: destination, from: source, downloader: downloader, session: session, declaredLength: declaredLength
            )
            return (destination, true)
        } catch {
            return (destination, false)
        }
    }
}
