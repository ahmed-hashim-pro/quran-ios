//
//  AutoTurnSettings.swift
//  QuranEngine
//

import Foundation
import Localization
import Preferences

/// My Stream's saved choices for the Mushaf's auto page turn, under the names of its Android app's
/// `auto_page_turn` preferences, plus the timing maths.
///
/// Smart mode gives each page time in proportion to the text on it: the reader sets how long a full page takes,
/// and a page with less text gets its share of that, never under `smartMinSeconds`. Fixed mode gives every page
/// the same time.
final class AutoTurnSettings {
    // MARK: Internal

    static let stepSeconds = 5
    static let fixedRange = 10 ... 600
    static let fixedDefault = 90
    static let fullPageRange = 30 ... 300
    static let fullPageDefault = 105
    static let smartMinSeconds = 15

    @Preference(smartKey) var smart: Bool
    /// True once the reader has chosen a speed, so the button starts straight away.
    @Preference(setUpKey) private(set) var isSetUp: Bool

    var fixedSeconds: Int {
        Self.clamp(fixedSecondsValue, Self.fixedRange)
    }

    var fullPageSeconds: Int {
        Self.clamp(fullPageSecondsValue, Self.fullPageRange)
    }

    /// What − and + move: the full-page time in Smart, the page time in Fixed.
    var activeSeconds: Int {
        smart ? fullPageSeconds : fixedSeconds
    }

    static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(range.upperBound, max(range.lowerBound, value))
    }

    /// Seconds a page stays up in Smart mode. When either count is unknown the page gets the full-page time.
    static func smartSeconds(fullPageSeconds: Int, words: Int, fullPageWords: Int) -> Int {
        guard words > 0, fullPageWords > 0 else {
            return fullPageSeconds
        }
        let seconds = (Double(fullPageSeconds) * Double(words) / Double(fullPageWords)).rounded()
        return max(smartMinSeconds, Int(seconds))
    }

    /// The median non-empty page: what a full page means for this print.
    static func fullPageWords(_ wordsPerPage: some Collection<Int>) -> Int {
        let pages = wordsPerPage.filter { $0 > 0 }.sorted()
        return pages.isEmpty ? 0 : pages[pages.count / 2]
    }

    /// "1:05", in the reader's digits.
    static func clock(_ seconds: Int) -> String {
        let minutes = NumberFormatter.shared.format(seconds / 60)
        let rest = seconds % 60
        let padding = rest < 10 ? NumberFormatter.shared.format(0) : ""
        return minutes + ":" + padding + NumberFormatter.shared.format(rest)
    }

    func save(smart: Bool, fixedSeconds: Int, fullPageSeconds: Int) {
        self.smart = smart
        fixedSecondsValue = Self.clamp(fixedSeconds, Self.fixedRange)
        fullPageSecondsValue = Self.clamp(fullPageSeconds, Self.fullPageRange)
        isSetUp = true
    }

    /// Moves the active value by `steps` × 5 seconds, saves it and returns it.
    @discardableResult
    func nudge(_ steps: Int) -> Int {
        let value = activeSeconds + steps * Self.stepSeconds
        save(
            smart: smart,
            fixedSeconds: smart ? fixedSeconds : value,
            fullPageSeconds: smart ? value : fullPageSeconds
        )
        return activeSeconds
    }

    // MARK: Private

    private static let smartKey = PreferenceKey<Bool>(key: "auto_page_turn.smart", defaultValue: true)
    private static let fixedKey = PreferenceKey<Int>(key: "auto_page_turn.fixed_seconds", defaultValue: fixedDefault)
    private static let fullKey = PreferenceKey<Int>(key: "auto_page_turn.full_page_seconds", defaultValue: fullPageDefault)
    private static let setUpKey = PreferenceKey<Bool>(key: "auto_page_turn.set_up", defaultValue: false)

    @Preference(fixedKey) private var fixedSecondsValue: Int
    @Preference(fullKey) private var fullPageSecondsValue: Int
}
