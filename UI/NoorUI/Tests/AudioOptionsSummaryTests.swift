import Localization
import XCTest
@testable import NoorUI

final class AudioOptionsSummaryTests: XCTestCase {
    func testDefaultsHideIndicatorAndSummary() {
        let summary = AudioOptionsSummary()
        XCTAssertFalse(summary.hasNonDefaultValues)
        XCTAssertEqual(summary.text, "")
    }

    func testVerseRepetitionAloneShowsSummary() {
        let summary = AudioOptionsSummary(verseRuns: .finite(3))
        XCTAssertTrue(summary.hasNonDefaultValues)
        XCTAssertEqual(summary.text, String(format: l("audio.summary.verse"), "×3"))
    }

    func testRangeRepetitionDoesNotRequireVerseRepetition() {
        let summary = AudioOptionsSummary(rangeRuns: .finite(2))
        XCTAssertTrue(summary.hasNonDefaultValues)
        XCTAssertEqual(summary.text, String(format: l("audio.summary.range"), "×2"))
    }

    func testEndlessRepetitionIsVisibleForEitherCount() {
        for summary in [AudioOptionsSummary(verseRuns: .indefinite), AudioOptionsSummary(rangeRuns: .indefinite)] {
            XCTAssertTrue(summary.hasNonDefaultValues)
            XCTAssertTrue(summary.text.contains("∞"))
            XCTAssertFalse(summary.text.contains("×"))
        }
    }

    func testSummaryCombinesVerseAndRangeInOrder() {
        let summary = AudioOptionsSummary(verseRuns: .finite(3), rangeRuns: .finite(2))
        XCTAssertEqual(summary.text, [
            String(format: l("audio.summary.verse"), "×3"),
            String(format: l("audio.summary.range"), "×2"),
        ].joined(separator: " · "))
    }
}
