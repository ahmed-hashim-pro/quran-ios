import Foundation
import Localization
import QuranAudio

public struct AudioOptionsSummary: Equatable {
    public init(verseRuns: Runs = .finite(1), rangeRuns: Runs = .finite(1)) {
        self.verseRuns = verseRuns
        self.rangeRuns = rangeRuns
    }

    public let verseRuns: Runs
    public let rangeRuns: Runs

    public var hasNonDefaultValues: Bool {
        verseRuns != .finite(1) || rangeRuns != .finite(1)
    }

    public var text: String {
        var parts: [String] = []
        if verseRuns != .finite(1) {
            parts.append(String(format: l("audio.summary.verse"), count(verseRuns)))
        }
        if rangeRuns != .finite(1) {
            parts.append(String(format: l("audio.summary.range"), count(rangeRuns)))
        }
        return parts.joined(separator: Locale.preferredLanguageLocale.partSeparator)
    }

    private func count(_ runs: Runs) -> String {
        switch runs {
        case .finite(let count): return "×" + NumberFormatter.shared.format(count)
        case .indefinite: return "∞"
        }
    }
}
