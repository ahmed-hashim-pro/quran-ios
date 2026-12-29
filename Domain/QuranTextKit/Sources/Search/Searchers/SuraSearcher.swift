//
//  SuraSearcher.swift
//
//
//  Created by Mohamed Afifi on 2021-11-16.
//

import QuranKit
import QuranLocalization
import QuranText

struct SuraSearcher: Searcher {
    func autocomplete(term: SearchTerm, quran: Quran) throws -> [SearchText] {
        let defaultSuraNames = quran.suras.map { $0.localizedName(withPrefix: true) }
        let arabicSuraNames = quran.suras.map { $0.localizedName(withPrefix: true, language: .arabic) }
        var suraNames = Set(defaultSuraNames)
        arabicSuraNames.forEach { suraNames.insert($0) }
        let surasCompletions = term.buildAutocompletions(searchResults: Array(suraNames))
        return surasCompletions
    }

    func search(for term: SearchTerm, quran: Quran) throws -> [SearchResults] {
        let items = quran.suras.flatMap { sura -> [SearchResult] in
            let defaultSuraName = sura.localizedName(withPrefix: true)
            let arabicSuraName = sura.localizedName(withPrefix: true, language: .arabic)
            let suraNames: Set<String> = [defaultSuraName, arabicSuraName]
            return suraNames.flatMap { suraName in
                let results = term.buildSearchResults(verses: [(verse: sura.firstVerse, text: suraName)])
                return results
            }
        }
        return [SearchResults(source: .quran, items: items.isEmpty ? namedAlike(term, quran: quran) : items)]
    }

    /// Names typed another way than they are written, and English ones whatever the app's language.
    private func namedAlike(_ term: SearchTerm, quran: Quran) -> [SearchResult] {
        guard let matcher = SuraNameMatcher(term.compactQuery) else {
            return []
        }
        return quran.suras.filter { sura in
            [nil, .arabic, .english].contains { matcher.matches(sura.localizedName(language: $0)) }
        }
        .prefix(Self.mostNames)
        .map { SearchResult(text: $0.localizedName(withPrefix: true), ranges: [], ayah: $0.firstVerse) }
    }

    /// Android's limit: more is a list of suras, not an answer.
    private static let mostNames = 8
}
