//
//  SuraNameMatcher.swift
//
//  Android's SurahNameSearch: the article is optional, apart or joined, and a long vowel may be doubled,
//  so "al kahf" finds Al-Kahf and "yaseen" finds Ya-Sin.
//

import Foundation

struct SuraNameMatcher {
    // MARK: Lifecycle

    init?(_ query: String) {
        typed = Name(query)
        guard typed.whole.count >= Self.shortest else {
            return nil
        }
    }

    // MARK: Internal

    func matches(_ suraName: String) -> Bool {
        let name = Name(suraName)
        // A name that keeps its article needs a query longer than it, or "al" lists the whole Mushaf.
        let whole = typed.whole.count > name.whole.count - (name.bare ?? name.whole).count ? name.whole : nil
        return [whole, name.bare].compactMap { $0 }.contains { form in
            [typed.whole, typed.bare].compactMap { $0 }.contains { query in
                query.count >= Self.shortestInside ? form.contains(query) : query.count >= Self.shortest && form.hasPrefix(query)
            }
        }
    }

    // MARK: Private

    private struct Name {
        // MARK: Lifecycle

        init(_ text: String) {
            let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .replacingOccurrences(of: "['’‘`ʿʾ\u{0640}]", with: "", options: .regularExpression)
                .replacingOccurrences(of: "[أإآٱ]", with: "ا", options: .regularExpression)
                .replacingOccurrences(of: "ى", with: "ي")
                .replacingOccurrences(of: "ة", with: "ه")
                .replacingOccurrences(of: "ee", with: "i")
                .replacingOccurrences(of: "oo", with: "u")
                .replacingOccurrences(of: "aa", with: "a")
            let words = folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            whole = words.joined()
            if let first = words.first, words.count > 1, Self.articles.contains(first) {
                bare = words.dropFirst().joined()
            } else if whole.hasPrefix("ال"), whole.count >= 4 {
                bare = String(whole.dropFirst(2))
            } else {
                bare = nil
            }
        }

        // MARK: Internal

        let whole: String
        let bare: String?

        // MARK: Private

        private static let articles: Set<String> = ["al", "an", "at", "ar", "as", "ash", "ad", "adh", "az", "the"]
    }

    private static let shortest = 2
    /// Inside a name, or "an" finds everything.
    private static let shortestInside = 4

    private let typed: Name
}
