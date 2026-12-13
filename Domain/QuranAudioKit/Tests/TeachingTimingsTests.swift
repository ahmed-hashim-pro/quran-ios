//
//  TeachingTimingsTests.swift
//  QuranEngine
//

import AudioTimingService
import QuranAudio
import QuranKit
import ReciterServiceFake
import XCTest
@testable import QuranAudioKit

final class WordTimingsTests: XCTestCase {
    func test_lastWordEnd_isTheLatestEndWhateverTheOrder() {
        XCTAssertEqual(WordTimings.lastWordEnd("1:100:400,2:400:900,3:900:700"), 900)
        XCTAssertEqual(WordTimings.lastWordEnd("1:100:900,2:900:500"), 900)
    }

    func test_lastWordEnd_skipsWhatCannotBeRead() {
        XCTAssertEqual(WordTimings.lastWordEnd("junk,1:100:400,2:x:800,3:900:500,4:0:0,5:10"), 400)
        XCTAssertNil(WordTimings.lastWordEnd("junk,2:900:500"))
    }

    func test_lastWordEnd_isNilWithNoWords() {
        XCTAssertNil(WordTimings.lastWordEnd(nil))
        XCTAssertNil(WordTimings.lastWordEnd(""))
    }

    func test_stop_adds150msAfterTheLastWord() {
        XCTAssertEqual(WordTimings.stop("1:100:400,2:400:900"), 1050)
        XCTAssertNil(WordTimings.stop(nil))
    }
}

final class TeacherSpanTests: XCTestCase {
    private let starts = [1: 1000, 2: 5000, 3: 9000, 999: 14000]

    func test_endsAtTheStopOfTheLastAyah() {
        XCTAssertEqual(TeacherSpan.milliseconds(starts: starts, stops: [2: 8700], from: 1, to: 2), 7700)
    }

    func test_withNoStop_endsAtTheNextAyahsStart() {
        XCTAssertEqual(TeacherSpan.milliseconds(starts: starts, stops: [:], from: 1, to: 2), 8000)
    }

    func test_forTheSurasLastAyah_endsAtTheSurasEnd() {
        XCTAssertEqual(TeacherSpan.milliseconds(starts: starts, stops: [:], from: 2, to: 3), 9000)
    }

    func test_isZeroWhenTheTimingsDoNotCoverThePiece() {
        XCTAssertEqual(TeacherSpan.milliseconds(starts: starts, stops: [:], from: 4, to: 4), 0)
        XCTAssertEqual(TeacherSpan.milliseconds(starts: [1: 1000], stops: [:], from: 1, to: 1), 0)
        XCTAssertEqual(TeacherSpan.milliseconds(starts: starts, stops: [1: 900], from: 1, to: 1), 0)
    }
}

final class TeachingStopTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        try reciter.writeTimingDatabase(rows)
    }

    override func tearDown() async throws {
        Reciter.cleanUpAudio()
        try await super.tearDown()
    }

    func test_teachingPlay_endsTheLastAyahAtItsLastWordsEndPlusTheTail() async throws {
        let request = try await build(from: 1, to: 2, teaching: true)

        let frames = try XCTUnwrap(request.getRequest().files.first?.frames)
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[0].endTime, nil)
        XCTAssertEqual(try XCTUnwrap(frames[1].endTime), 9.05, accuracy: 0.0001)
    }

    func test_anOrdinaryPlay_endsWhereItAlwaysDid() async throws {
        let request = try await build(from: 1, to: 2, teaching: false)

        let last = try XCTUnwrap(request.getRequest().files.first?.frames.last)
        XCTAssertNil(last.endTime)
        XCTAssertEqual(request.getRequest().endTime, 12.0)
    }

    func test_teachingPlay_withNoWordTimings_endsWhereItOrdinarilyWould() async throws {
        try reciter.writeTimingDatabase(rows, wordsColumn: false)

        let request = try await build(from: 1, to: 2, teaching: true)

        let last = try XCTUnwrap(request.getRequest().files.first?.frames.last)
        XCTAssertNil(last.endTime)
        XCTAssertEqual(request.getRequest().endTime, 12.0)
    }

    func test_teachingPlay_ignoresAStopBeforeTheAyahStarts() async throws {
        try reciter.writeTimingDatabase([
            TimingDatabaseRow(sura: 1, ayah: 1, time: 5000, words: "1:5100:5200"),
            TimingDatabaseRow(sura: 1, ayah: 2, time: 9000, words: "1:1:2"),
            TimingDatabaseRow(sura: 1, ayah: 999, time: 12000),
        ])

        let request = try await build(from: 1, to: 2, teaching: true)

        XCTAssertEqual(request.getRequest().files.first?.frames.last?.endTime, 12.0, "The sura's end, as without a stop")
    }

    func test_teacherSpan_readsOneReadingFromTheDatabase() async {
        let span = await ReciterTimingRetriever().teacherSpanMilliseconds(for: reciter, sura: 1, from: 1, to: 2)

        XCTAssertEqual(span, 9050 - 1000)
    }

    func test_teacherSpan_isZeroWithNoDatabaseOnThePhone() async {
        Reciter.cleanUpAudio()

        let span = await ReciterTimingRetriever().teacherSpanMilliseconds(for: reciter, sura: 1, from: 1, to: 2)

        XCTAssertEqual(span, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reciter.localFolder().url.path), "Nothing was created to look")
    }

    // MARK: Private

    private let reciter = Reciter.gaplessReciter
    private let quran = Quran.hafsMadani1405

    private let rows = [
        TimingDatabaseRow(sura: 1, ayah: 0, time: 200),
        TimingDatabaseRow(sura: 1, ayah: 1, time: 1000, words: "1:1100:2000,2:2000:4900"),
        TimingDatabaseRow(sura: 1, ayah: 2, time: 5000, words: "1:5100:6000,2:6000:8900"),
        TimingDatabaseRow(sura: 1, ayah: 3, time: 12000, words: "1:12100:13000"),
        TimingDatabaseRow(sura: 1, ayah: 999, time: 15000),
    ]

    private func build(from: Int, to: Int, teaching: Bool) async throws -> QuranAudioRequest {
        let start = try XCTUnwrap(AyahNumber(quran: quran, sura: 1, ayah: from))
        let end = try XCTUnwrap(AyahNumber(quran: quran, sura: 1, ayah: to))
        return try await GaplessAudioRequestBuilder().buildRequest(
            with: reciter, from: start, to: end, frameRuns: .finite(1), requestRuns: .finite(2), streaming: false, teaching: teaching
        )
    }
}
