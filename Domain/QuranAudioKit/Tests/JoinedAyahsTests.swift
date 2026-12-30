//
//  JoinedAyahsTests.swift
//  QuranEngine
//

import AudioTimingService
import QuranAudio
import QuranKit
import ReciterServiceFake
import XCTest
@testable import QuranAudioKit

/// Some slow recitations read two ayahs in one breath: both start at the same time in the timing database.
final class JoinedAyahsTests: XCTestCase {
    override func tearDown() async throws {
        Reciter.cleanUpAudio()
        try await super.tearDown()
    }

    func test_ayahsReadTogether_areOneFrameNamedByTheFirst() async throws {
        let request = try await build(from: 1, to: 4, rows: rows())

        let file = try XCTUnwrap(request.getRequest().files.first)
        XCTAssertEqual(file.frames.map(\.startTime), [1, 5, 9])
        XCTAssertEqual((0 ..< 3).map { request.getAyahNumberFrom(fileIndex: 0, frameIndex: $0).ayah }, [1, 2, 4])
        XCTAssertEqual(request.getRequest().endTime, 12)
    }

    func test_aRangeEndingOnTheFirstOfThem_playsThemBoth() async throws {
        let request = try await build(from: 2, to: 2, rows: rows())

        XCTAssertEqual(request.getRequest().endTime, 9)
    }

    func test_aLesson_stopsAfterTheLastOfThem() async throws {
        let words = [2: "1:5100:6000", 3: "1:6000:8000", 4: "1:9100:10000"]

        let request = try await build(from: 2, to: 2, rows: rows(words: words), teaching: true)

        XCTAssertEqual(try XCTUnwrap(request.getRequest().files.first?.frames.last?.endTime), 8.15, accuracy: 0.0001)
    }

    func test_anEndOfSuraBeforeItsLastAyah_isNotBelieved() async throws {
        for end in [0, 4000, 9000] {
            let request = try await build(from: 4, to: 4, rows: rows(end: end))

            XCTAssertNil(request.getRequest().endTime)
            XCTAssertNil(try XCTUnwrap(request.getRequest().files.first?.frames.last).endTime)
        }
    }

    func test_aLesson_skipsALongOpeningToItsFirstAyah() async throws {
        let long = [
            TimingDatabaseRow(sura: 1, ayah: 0, time: 200),
            TimingDatabaseRow(sura: 1, ayah: 1, time: 25000),
            TimingDatabaseRow(sura: 1, ayah: 2, time: 40000),
        ]

        let lesson = try await build(from: 1, to: 1, rows: long, requestRuns: .finite(1), teaching: true)
        let ordinary = try await build(from: 1, to: 1, rows: long, requestRuns: .finite(1))
        let short = try await build(from: 1, to: 1, rows: rows(), requestRuns: .finite(1), teaching: true)

        XCTAssertEqual(lesson.getRequest().files.first?.frames.first?.startTime, 25)
        XCTAssertEqual(ordinary.getRequest().files.first?.frames.first?.startTime, 0)
        XCTAssertEqual(short.getRequest().files.first?.frames.first?.startTime, 0)
    }

    func test_joinedAyahs_areTheOnesStartingWithTheNext() async throws {
        try reciter.writeTimingDatabase(rows())

        let joined = await ReciterTimingRetriever().joinedAyahs(for: reciter, sura: 1)

        XCTAssertEqual(joined, [2])
    }

    func test_joinedAyahs_areNoneWithNoDatabaseOnThePhone() async {
        let joined = await ReciterTimingRetriever().joinedAyahs(for: reciter, sura: 1)

        XCTAssertEqual(joined, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: reciter.localFolder().url.path), "Nothing was created to look")
    }

    func test_teacherSpan_runsToTheNextLaterStartAndIgnoresAWrongEnd() {
        let starts = [1: 1000, 2: 5000, 3: 5000, 4: 9000]
        XCTAssertEqual(TeacherSpan.milliseconds(starts: starts, stops: [:], from: 2, to: 2), 4000)
        for end in [0, 4000, 9000] {
            XCTAssertEqual(TeacherSpan.milliseconds(starts: starts.merging([999: end]) { $1 }, stops: [:], from: 2, to: 4), 0)
        }
    }

    // MARK: Private

    private let reciter = Reciter.gaplessReciter

    private func rows(words: [Int: String] = [:], end: Int = 12000) -> [TimingDatabaseRow] {
        [0: 200, 1: 1000, 2: 5000, 3: 5000, 4: 9000, 999: end].sorted { $0.key < $1.key }
            .map { TimingDatabaseRow(sura: 1, ayah: $0.key, time: $0.value, words: words[$0.key]) }
    }

    private func build(
        from: Int, to: Int, rows: [TimingDatabaseRow], requestRuns: Runs = .finite(2), teaching: Bool = false
    ) async throws -> QuranAudioRequest {
        Reciter.cleanUpAudio()
        try reciter.writeTimingDatabase(rows)
        let quran = Quran.hafsMadani1405
        let start = try XCTUnwrap(AyahNumber(quran: quran, sura: 1, ayah: from))
        let end = try XCTUnwrap(AyahNumber(quran: quran, sura: 1, ayah: to))
        return try await GaplessAudioRequestBuilder().buildRequest(
            with: reciter, from: start, to: end, frameRuns: .finite(1), requestRuns: requestRuns, streaming: false, teaching: teaching
        )
    }
}
