//
//  ShareableVerseTextRetrieverTests.swift
//
//
//  Created by Mohamed Afifi on 2021-12-19.
//

import QuranKit
import QuranText
import TranslationService
import TranslationServiceFake
import VerseTextPersistence
import XCTest
@testable import QuranTextKit

final class ShareableVerseTextRetrieverTests: XCTestCase {
    // MARK: Internal

    override func setUp() async throws {
        try await super.setUp()

        localTranslationsFake = LocalTranslationsFake()
        let localtranslationsRetriever = localTranslationsFake.retriever
        let persistence = GRDBQuranVerseTextPersistence(mode: .share, fileURL: TestData.quranTextURL)
        textService = QuranTextDataService(
            localTranslationRetriever: localtranslationsRetriever,
            arabicPersistence: persistence,
            translationsPersistenceBuilder: TestData.translationsPersistenceBuilder
        )

        shareableTextRetriever = ShareableVerseTextRetriever(
            textService: textService,
            shareableVersePersistence: persistence,
            localTranslationsRetriever: localtranslationsRetriever
        )

        let selectedTranslationsPreferences = SelectedTranslationsPreferences.shared
        selectedTranslationsPreferences.selectedTranslationIds = translations.map(\.id)

        try await localTranslationsFake.setTranslations(translations)
    }

    override func tearDown() {
        super.tearDown()
        localTranslationsFake.tearDown()
        localTranslationsFake = nil
        textService = nil
        shareableTextRetriever = nil
    }

    func testShareArabicText() async throws {
        statePreferences.quranMode = .arabic
        let tests = [
            (
                verses: [quran.suras[0].verses[2]],
                result: thirdAyahShareText
            ),
            (
                verses: [quran.suras[0].verses[0], quran.suras[0].verses[1], quran.suras[0].verses[2]],
                result: ["\(rightToLeftMark)بِسۡمِ ٱللَّهِ ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ﴿ ١ ﴾\(endMark) \(rightToLeftMark)ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَـٰلَمِینَ﴿ ٢ ﴾\(endMark) \(rightToLeftMark)ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ﴿ ٣ ﴾\(endMark)",
                         "",
                         "Al-Fātihah, Ayah 1 - Al-Fātihah, Ayah 3"]
            ),
        ]
        for test in tests {
            let versesText = try await shareableTextRetriever.textForVerses(test.verses)
            XCTAssertEqual(test.result, versesText)
        }
    }

    func testShareArabicText_summarizesEachRunOfConsecutiveVerses() async throws {
        statePreferences.quranMode = .arabic
        let verses = quran.suras[0].verses
        let versesText = try await shareableTextRetriever.textForVerses([verses[0], verses[1], verses[3]])

        XCTAssertEqual(versesText.last, "Al-Fātihah, Ayah 1 - Al-Fātihah, Ayah 2; Al-Fātihah, Ayah 4")
    }

    func testShareTranslationText() async throws {
        statePreferences.quranMode = .translation

        let tests = [
            (
                verses: [quran.suras[0].verses[2]],
                result: ["\(rightToLeftMark)ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ﴿ ٣ ﴾\(endMark)",
                         "",
                         "• Khan & Hilai:",
                         TestData.translationTextAt(translations[0], quran.suras[0].verses[2]),
                         "",
                         "• Sahih International:",
                         TestData.translationTextAt(translations[1], quran.suras[0].verses[2]),
                         "",
                         "Al-Fātihah, Ayah 3"]
            ),
            (
                verses: [quran.suras[0].verses[0], quran.suras[0].verses[1], quran.suras[0].verses[2]],
                result: ["\(rightToLeftMark)بِسۡمِ ٱللَّهِ ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ﴿ ١ ﴾\(endMark) \(rightToLeftMark)ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَـٰلَمِینَ﴿ ٢ ﴾\(endMark) \(rightToLeftMark)ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ﴿ ٣ ﴾\(endMark)",
                         "",
                         "• Khan & Hilai:",
                         TestData.translationTextAt(translations[0], quran.suras[0].verses[0]),
                         TestData.translationTextAt(translations[0], quran.suras[0].verses[1]),
                         TestData.translationTextAt(translations[0], quran.suras[0].verses[2]),
                         "",
                         "• Sahih International:",
                         TestData.translationTextAt(translations[1], quran.suras[0].verses[0]),
                         TestData.translationTextAt(translations[1], quran.suras[0].verses[1]),
                         TestData.translationTextAt(translations[1], quran.suras[0].verses[2]),
                         "",
                         "Al-Fātihah, Ayah 1 - Al-Fātihah, Ayah 3"]
            ),
        ]
        for test in tests {
            let versesText = try await shareableTextRetriever.textForVerses(test.verses)
            XCTAssertEqual(test.result, versesText)
        }
    }

    func testShareTranslationTextReferenceVerse() async throws {
        statePreferences.quranMode = .translation

        try await localTranslationsFake.setTranslations([TestData.khanTranslation])

        let numberReference = try await shareableTextRetriever.textForVerses([quran.suras[1].verses[49]])
        XCTAssertEqual(numberReference, ["\(rightToLeftMark)وَإِذۡ فَرَقۡنَا بِكُمُ ٱلۡبَحۡرَ فَأَنجَیۡنَـٰكُمۡ وَأَغۡرَقۡنَاۤ ءَالَ فِرۡعَوۡنَ وَأَنتُمۡ تَنظُرُونَ﴿ ٥٠ ﴾\(endMark)",
                                         "",
                                         "• Khan & Hilai:",
                                         "See ayah 38.",
                                         "",
                                         "Al-Baqarah, Ayah 50"])

        let verseSavedAsTextReference = try await shareableTextRetriever.textForVerses([quran.suras[1].verses[50]])
        XCTAssertEqual(verseSavedAsTextReference, ["\(rightToLeftMark)وَإِذۡ وَ ٰ⁠عَدۡنَا مُوسَىٰۤ أَرۡبَعِینَ لَیۡلَةࣰ ثُمَّ ٱتَّخَذۡتُمُ ٱلۡعِجۡلَ مِنۢ بَعۡدِهِۦ وَأَنتُمۡ ظَـٰلِمُونَ﴿ ٥١ ﴾\(endMark)",
                                                   "",
                                                   "• Khan & Hilai:",
                                                   "See ayah 38.",
                                                   "",
                                                   "Al-Baqarah, Ayah 51"])
    }

    func testStudyTextHasTheShareArabicAndEveryChosenTranslation() async throws {
        let verse = quran.suras[1].verses[49]
        statePreferences.quranMode = .translation
        let shareLines = try await shareableTextRetriever.textForVerses([verse])
        let card = try await shareableTextRetriever.cardForVerses([verse])

        for mode in [QuranMode.arabic, .translation] {
            statePreferences.quranMode = mode

            let study = try await shareableTextRetriever.studyText(for: verse)

            XCTAssertEqual(study.verse, verse)
            XCTAssertFalse(study.arabic.isEmpty)
            XCTAssertEqual(study.arabic, card.arabic)
            XCTAssertEqual(study.translations.map(\.name), ["Khan & Hilai", "Sahih International"])
            // Share's lines: Arabic, "", heading, text, "", heading, text, "", reference.
            XCTAssertEqual(study.translations.map(\.text), [shareLines[3], shareLines[6]])
        }
    }

    func testShareTextIsTheSameBeforeAndAfterTheStudyText() async throws {
        statePreferences.quranMode = .arabic
        let verse = quran.suras[0].verses[2]
        let before = try await shareableTextRetriever.textForVerses([verse])

        _ = try await shareableTextRetriever.studyText(for: verse)
        let after = try await shareableTextRetriever.textForVerses([verse])

        XCTAssertEqual(before, thirdAyahShareText)
        XCTAssertEqual(after, before)
    }

    func testStudyTextWithNoTranslation() async throws {
        try await localTranslationsFake.setTranslations([])

        let study = try await shareableTextRetriever.studyText(for: quran.suras[0].verses[2])

        XCTAssertFalse(study.arabic.isEmpty)
        XCTAssertEqual(study.translations, [])
    }

    func testStudyTextLeavesOutATranslationThatIsNotDownloaded() async throws {
        try await localTranslationsFake.setTranslations([])
        try await localTranslationsFake.insertTranslation(TestData.khanTranslation, installedVersion: nil, downloaded: false)
        SelectedTranslationsPreferences.shared.selectedTranslationIds = [TestData.khanTranslation.id]

        let study = try await shareableTextRetriever.studyText(for: quran.suras[0].verses[2])

        XCTAssertEqual(study.translations, [])
    }

    func testStudyTextMarksRightToLeftLanguages() async throws {
        let khan = TestData.khanTranslation
        let urdu = Translation(
            id: 3,
            displayName: "Urdu",
            translator: nil,
            translatorForeign: nil,
            fileURL: khan.fileURL,
            fileName: khan.fileName,
            languageCode: "ur",
            version: khan.version,
            installedVersion: khan.installedVersion
        )
        try await localTranslationsFake.setTranslations([urdu, TestData.sahihTranslation])

        let study = try await shareableTextRetriever.studyText(for: quran.suras[0].verses[2])

        XCTAssertEqual(study.translations.map(\.languageCode), ["ur", ""])
        XCTAssertEqual(study.translations.map(\.isRightToLeft), [true, false])
        XCTAssertEqual(study.translations.first?.text, TestData.translationTextAt(khan, quran.suras[0].verses[2]))
    }

    // MARK: Private

    private var thirdAyahShareText: [String] {
        ["\(rightToLeftMark)ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ﴿ ٣ ﴾\(endMark)",
         "",
         "Al-Fātihah, Ayah 3"]
    }

    private var shareableTextRetriever: ShareableVerseTextRetriever!
    private var textService: QuranTextDataService!
    private var localTranslationsFake: LocalTranslationsFake!
    private let quran = Quran.hafsMadani1405
    private let statePreferences = QuranContentStatePreferences.shared
    private let rightToLeftMark = "\u{202B}"
    private let endMark = "\u{202C}"
    private let translations = [
        TestData.khanTranslation,
        TestData.sahihTranslation,
    ]
}
