//
//  AudioFilesTests.swift
//  QuranEngine
//

import Foundation
import QuranAudio
import ReciterServiceFake
import SystemDependencies
import XCTest
@testable import ReciterService

final class AudioFilesTests: XCTestCase {
    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        Reciter.cleanUpAudio()
    }

    func test_aRecitationFileWithSomethingInIt_isUsable() throws {
        let file = try write("001.mp3", bytes: 12)

        XCTAssertTrue(AudioFiles().isUsable(file))
        XCTAssertTrue(AudioFiles().usableOrDelete(file))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func test_anEmptyRecitationFile_isMissingAndDeleted() throws {
        let file = try write("001.mp3", bytes: 0)

        XCTAssertFalse(AudioFiles().isUsable(file))
        XCTAssertFalse(AudioFiles().usableOrDelete(file))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func test_aFileThatIsNotThere_isMissing() {
        XCTAssertFalse(AudioFiles().usableOrDelete(directory.appendingPathComponent("none.mp3")))
    }

    func test_aTimingDatabaseWithItsTable_isUsable() throws {
        try reciter.writeTimingDatabase([TimingDatabaseRow(sura: 1, ayah: 1, time: 10)])
        let file = try XCTUnwrap(reciter.localDatabasePath).url

        XCTAssertTrue(AudioFiles().timingDatabaseUsableOrDelete(file, archive: nil))
    }

    func test_anEmptyTimingDatabase_isDeletedWithItsArchive() throws {
        let (file, archive) = try emptyDatabaseWithArchive()

        XCTAssertFalse(AudioFiles().timingDatabaseUsableOrDelete(file, archive: archive))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.path))
    }

    func test_aTimingDatabaseWithoutTheTimingsTable_isDeleted() throws {
        let file = try XCTUnwrap(reciter.localDatabasePath).url
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not a database, and long enough to have a size".utf8).write(to: file)

        XCTAssertFalse(AudioFiles().timingDatabaseUsableOrDelete(file, archive: nil))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func test_unzipping_replacesAnEmptyDatabaseLeftBehind() async throws {
        try reciter.prepareGaplessReciterForTests(unZip: false)
        let file = try XCTUnwrap(reciter.localDatabasePath).url
        FileManager.default.createFile(atPath: file.path, contents: Data())

        try await AudioUnzipper().unzip(reciter: reciter)

        XCTAssertTrue(AudioFiles().isTimingDatabaseUsable(file))
    }

    // MARK: Private

    private var directory: URL!
    private let reciter = Reciter.gaplessReciter

    private func write(_ name: String, bytes: Int) throws -> URL {
        let file = directory.appendingPathComponent(name)
        try Data(count: bytes).write(to: file)
        return file
    }

    private func emptyDatabaseWithArchive() throws -> (URL, URL) {
        let file = try XCTUnwrap(reciter.localDatabasePath).url
        let archive = try XCTUnwrap(reciter.localZipPath).url
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: file.path, contents: Data())
        try Data(count: 8).write(to: archive)
        return (file, archive)
    }
}
