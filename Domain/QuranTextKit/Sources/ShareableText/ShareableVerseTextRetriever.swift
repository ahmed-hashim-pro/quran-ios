//
//  ShareableVerseTextRetriever.swift
//  Quran
//
//  Created by Mohamed Afifi on 4/4/17.
//
//  Quran for iOS is a Quran reading application for iOS.
//  Copyright (C) 2017  Quran.com
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//

import Foundation
import Localization
import QuranKit
import QuranLocalization
import QuranText
import TranslationService
import VerseTextPersistence

/// quran_android's share card for the selected verses: the Arabic, marked with each verse's number when there are
/// several, its reference, and the first translation the reader shows, when it shows translations.
public struct ShareableVerseCard: Sendable, Equatable {
    public let verses: [AyahNumber]
    public let arabic: String
    public let reference: String
    public let translation: String?
}

/// One verse for study: the share card's Arabic and each chosen, downloaded translation as Share words it.
public struct ShareableVerseStudy: Sendable, Equatable {
    public let verse: AyahNumber
    public let arabic: String
    public let translations: [ShareableVerseTranslation]
}

public struct ShareableVerseTranslation: Sendable, Equatable {
    public let name: String
    public let languageCode: String
    public let text: String
    public let isRightToLeft: Bool
}

public struct ShareableVerseTextRetriever {
    // MARK: Lifecycle

    public init(databasesURL: URL, quranFileURL: URL) {
        textService = QuranTextDataService(databasesURL: databasesURL, quranFileURL: quranFileURL)
        shareableVersePersistence = GRDBQuranVerseTextPersistence(mode: .share, fileURL: quranFileURL)
        localTranslationsRetriever = LocalTranslationsRetriever(databasesURL: databasesURL)
    }

    init(
        textService: QuranTextDataService,
        shareableVersePersistence: any VerseTextPersistence,
        localTranslationsRetriever: LocalTranslationsRetriever
    ) {
        self.textService = textService
        self.shareableVersePersistence = shareableVersePersistence
        self.localTranslationsRetriever = localTranslationsRetriever
    }

    // MARK: Public

    public func textForVerses(_ verses: [AyahNumber]) async throws -> [String] {
        async let arabicText = arabicScript(for: verses)
        async let translationText = translations(for: verses)

        let result = try await [arabicText, translationText].flatMap { $0 }
        return result + ["", versesSummary(verses)]
    }

    public func cardForVerses(_ verses: [AyahNumber]) async throws -> ShareableVerseCard {
        let texts = try await verses.asyncMap { try await shareableVersePersistence.textForVerse($0).text }
        let arabic = verses.count > 1
            ? zip(verses, texts).map { verse, text in "\(text) ﴿\(NumberFormatter.arabicNumberFormatter.format(verse.ayah))﴾" }.joined(separator: " ")
            : texts.joined(separator: " ")
        return try await ShareableVerseCard(verses: verses, arabic: arabic, reference: cardReference(verses), translation: firstTranslation(for: verses))
    }

    /// Unlike Share and the card, gives the translations whatever the reading mode.
    public func studyText(for verse: AyahNumber) async throws -> ShareableVerseStudy {
        let arabic = try await shareableVersePersistence.textForVerse(verse).text
        let translations = try await selectedTranslations().filter(\.isDownloaded)
        let texts = try await textService.textForVerses([verse], translations: translations)[verse]?.translations ?? []
        return ShareableVerseStudy(
            verse: verse,
            arabic: arabic,
            translations: zip(translations, texts).map { translation, text in
                ShareableVerseTranslation(
                    name: translation.translationName,
                    languageCode: translation.languageCode,
                    text: stringFromTranslationText(text),
                    isRightToLeft: Locale.characterDirection(forLanguage: translation.languageCode) == .rightToLeft
                )
            }
        )
    }

    // MARK: Private

    private let preferences = QuranContentStatePreferences.shared
    private let selectedTranslationsPreferences = SelectedTranslationsPreferences.shared
    private let textService: QuranTextDataService
    private let shareableVersePersistence: any VerseTextPersistence
    private let localTranslationsRetriever: LocalTranslationsRetriever

    /// A note from Quran.com can cover verses that aren't consecutive, so each run gets its own range, separated by
    /// the localized list separator as the note editor's title separates them.
    private func versesSummary(_ verses: [AyahNumber]) -> String {
        verses.consecutiveRanges()
            .map { range in
                if range.lowerBound == range.upperBound {
                    return range.lowerBound.localizedName
                }
                return lFormat("quran.range", range.lowerBound.localizedName, range.upperBound.localizedName)
            }
            .joined(separator: l("list.separator"))
    }

    /// quran_android's sura_ayah_sharing_str for the first verse, with "–last" for a range in the same sura.
    private func cardReference(_ verses: [AyahNumber]) -> String {
        guard let first = verses.first else {
            return ""
        }
        let reference = lFormat("sura_ayah_sharing_str", table: .android, first.sura.localizedName(), first.ayah)
        guard let last = verses.last, last.sura == first.sura, last.ayah > first.ayah else {
            return reference
        }
        return reference + "–" + NumberFormatter.shared.format(last.ayah)
    }

    private func firstTranslation(for verses: [AyahNumber]) async throws -> String? {
        guard preferences.quranMode == .translation, let translation = try await selectedTranslations().first else {
            return nil
        }
        let verseTexts = try await textService.textForVerses(verses, translations: [translation])
        let text = verses
            .compactMap { verseTexts[$0]?.translations.first.map(stringFromTranslationText) }
            .joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    private func arabicText(for verse: AyahNumber) async throws -> String {
        let verseNumber = NumberFormatter.arabicNumberFormatter.format(verse.ayah)

        // Avoid the arabic text to be displayed in the wrong direction in LTR languages
        let rightToLeftMark = "\u{202B}"
        let endMark = "\u{202C}"

        let quranText = try await shareableVersePersistence.textForVerse(verse)
        let arabicVerse = quranText.text + "﴿ \(verseNumber) ﴾"

        return "\(rightToLeftMark)\(arabicVerse)\(endMark)"
    }

    private func arabicScript(for verses: [AyahNumber]) async throws -> [String] {
        // TODO: improve performance by parallize the loading
        let arabicAyahsText = try await verses.asyncMap { try await arabicText(for: $0) }
            .joined(separator: " ")
        return [arabicAyahsText]
    }

    private func translations(for verses: [AyahNumber]) async throws -> [String] {
        guard preferences.quranMode == .translation else {
            return []
        }

        let translations = try await selectedTranslations()
        let verseTexts = try await textService.textForVerses(verses, translations: translations)
        let orderedVerseTexts = verses.compactMap { verseTexts[$0] }
        return versesTranslationsText(translations: translations, verseTexts: orderedVerseTexts)
    }

    private func versesTranslationsText(translations: [Translation], verseTexts: [VerseText]) -> [String] {
        var components = [""]

        for (index, translation) in translations.enumerated() {
            // translator
            components.append(lFormat("translation.share.heading", translation.translationName))

            // translation text for all verses
            components.append(contentsOf: verseTexts.map { stringFromTranslationText($0.translations[index]) })

            // separate multiple translations
            components.append("")
        }

        return components.dropLast()
    }

    private func selectedTranslations() async throws -> [Translation] {
        let localTranslations = try await localTranslationsRetriever.getLocalTranslations()
        return selectedTranslationsPreferences.selectedTranslations(from: localTranslations)
    }

    private func stringFromTranslationText(_ text: TranslationText) -> String {
        switch text {
        case .reference(let verse):
            return lFormat("translation.text.see-referenced-verse", verse.ayah)
        case .string(let string):
            return string.text
        }
    }
}
