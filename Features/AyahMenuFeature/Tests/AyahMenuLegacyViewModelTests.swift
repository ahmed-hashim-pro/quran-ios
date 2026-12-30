#if !QURAN_SYNC
import AnalyticsFake
import AnnotationsService
import AppDependencies
import Combine
import QuranAnnotations
import QuranKit
import QuranResources
import QuranTextKit
import UIKit
import XCTest
@testable import AyahMenuFeature
@testable import NotePersistence

@MainActor
final class AyahMenuLegacyViewModelTests: XCTestCase {
    func test_updateHighlightPersistsSelectedColorAndDismissesMenu() async {
        let persistence = NotePersistenceSpy()
        let sut = makeSUT(persistence: persistence)
        let listener = ListenerSpy()
        sut.listener = listener

        await sut.updateHighlight(color: .blue)

        XCTAssertEqual(persistence.setNoteCall, .init(
            note: nil,
            verses: [
                VersePersistenceModel(ayah: 7, sura: 1),
                VersePersistenceModel(ayah: 1, sura: 2),
            ],
            color: HighlightColor.blue.rawValue
        ))
        XCTAssertTrue(listener.didDismiss)
    }

    func test_tag_handsTheSelectionToTheListener() {
        let sut = makeSUT(canTag: true)
        let listener = ListenerSpy()
        sut.listener = listener

        XCTAssertTrue(sut.canTag)
        sut.tag()

        XCTAssertEqual(listener.taggedVerses, sut.verses)
    }

    func test_tafsir_handsTheSelectionToTheListener_andIsOffUnlessTheMenuAsksForIt() {
        let sut = makeSUT(canShowTafsir: true)
        let listener = ListenerSpy()
        sut.listener = listener

        XCTAssertTrue(sut.canShowTafsir)
        sut.showTafsir()

        XCTAssertEqual(listener.tafsirVerses, sut.verses)
        XCTAssertFalse(makeSUT().canShowTafsir)
    }

    func test_tagIsOffUnlessTheMenuAsksForIt() {
        XCTAssertFalse(makeSUT().canTag)
    }

    func test_share_sharesSelectedVerseText() async throws {
        let originalQuranMode = QuranContentStatePreferences.shared.quranMode
        defer { QuranContentStatePreferences.shared.quranMode = originalQuranMode }
        QuranContentStatePreferences.shared.quranMode = .arabic
        let sut = makeSUT(
            verses: [AyahNumber(quran: .hafsMadani1405, sura: 1, ayah: 1)!],
            quranFileURL: QuranResources.quranUthmaniV2Database
        )
        let listener = ListenerSpy()
        sut.listener = listener

        await sut.share()

        let sharedText = try XCTUnwrap(listener.sharedLines?.first)
        XCTAssertEqual(listener.sharedLines?.count, 1)
        XCTAssertTrue(sharedText.contains("﴿ ١ ﴾"))
        XCTAssertTrue(sharedText.hasSuffix("\n\nAl-Fātihah, Ayah 1"))
        XCTAssertTrue(listener.shownErrors.isEmpty)
    }

    func test_shareLink_sharesSurahAndAyahOverTheHostLink() throws {
        let sut = makeSUT(verses: [AyahNumber(quran: .hafsMadani1405, sura: 2, ayah: 255)!], shareLink: hostLink)
        let listener = ListenerSpy()
        sut.listener = listener

        XCTAssertTrue(sut.canShareLink)
        sut.shareLink()

        let shared = try XCTUnwrap(listener.sharedLines?.first)
        XCTAssertTrue(shared.hasPrefix("Surah "))
        XCTAssertTrue(shared.hasSuffix(": 255\nhttps://example.com/ayah/2/255"))
    }

    func test_shareLinkIsOffWithoutAHostLink() {
        XCTAssertFalse(makeSUT().canShareLink)
    }

    func test_share_signsTheTextWithTheHostLink() async throws {
        let originalQuranMode = QuranContentStatePreferences.shared.quranMode
        defer { QuranContentStatePreferences.shared.quranMode = originalQuranMode }
        QuranContentStatePreferences.shared.quranMode = .arabic
        let sut = makeSUT(
            verses: [AyahNumber(quran: .hafsMadani1405, sura: 1, ayah: 1)!],
            quranFileURL: QuranResources.quranUthmaniV2Database,
            shareLink: hostLink
        )
        let listener = ListenerSpy()
        sut.listener = listener

        await sut.share()

        let shared = try XCTUnwrap(listener.sharedLines?.first)
        XCTAssertTrue(shared.hasSuffix("Al-Fātihah, Ayah 1\n\n— via Host: https://example.com/ayah/2/255"))
    }

    func test_shareCard_handsTheVersesTextReferenceAndRangeToTheListener() async throws {
        let originalQuranMode = QuranContentStatePreferences.shared.quranMode
        defer { QuranContentStatePreferences.shared.quranMode = originalQuranMode }
        QuranContentStatePreferences.shared.quranMode = .arabic
        let sut = makeSUT(
            verses: [AyahNumber(quran: .hafsMadani1405, sura: 1, ayah: 1)!, AyahNumber(quran: .hafsMadani1405, sura: 1, ayah: 2)!],
            quranFileURL: QuranResources.quranUthmaniV2Database,
            canShareCard: true
        )
        let listener = ListenerSpy()
        sut.listener = listener

        XCTAssertTrue(sut.canShareCard)
        await sut.shareCard()

        let card = try XCTUnwrap(listener.sharedCard)
        XCTAssertTrue(card.arabic.contains("﴿١﴾"))
        XCTAssertTrue(card.arabic.contains("﴿٢﴾"))
        XCTAssertTrue(card.reference.hasSuffix(": 1–2"))
        XCTAssertNil(card.translation)
    }

    func test_shareCardIsOffUnlessTheMenuAsksForIt_andWhereTextCannotBeShared() {
        XCTAssertFalse(makeSUT().canShareCard)
        XCTAssertFalse(makeSUT(canShareCard: true, canShareText: false).canShareCard)
    }

    func test_share_showsErrorWhenVerseTextIsUnavailable() async {
        let sut = makeSUT()
        let listener = ListenerSpy()
        sut.listener = listener

        await sut.share()

        XCTAssertEqual(listener.shownErrors.count, 1)
        XCTAssertNil(listener.sharedLines)
    }

    func test_copy_showsErrorWhenVerseTextIsUnavailable() async {
        let sut = makeSUT()
        let listener = ListenerSpy()
        sut.listener = listener

        await sut.copy()

        XCTAssertEqual(listener.shownErrors.count, 1)
        // `showError` dismisses the menu itself; dismissing it first would leave that dismissal in flight.
        XCTAssertFalse(listener.didDismiss)
    }

    private func makeSUT(
        persistence: NotePersistence = NotePersistenceSpy(),
        verses: [AyahNumber] = [
            AyahNumber(quran: .hafsMadani1405, sura: 1, ayah: 7)!,
            AyahNumber(quran: .hafsMadani1405, sura: 2, ayah: 1)!,
        ],
        canTag: Bool = false,
        canShowTafsir: Bool = false,
        quranFileURL: URL? = nil,
        shareLink: AyahShareLink? = nil,
        canShareCard: Bool = false,
        canShareText: Bool = true
    ) -> AyahMenuViewModel {
        let unavailableDatabase = URL(fileURLWithPath: "/tmp/unavailable-quran-database")
        return AyahMenuViewModel(deps: .init(
            sourceView: UIView(),
            pointInView: .zero,
            verses: verses,
            textRetriever: ShareableVerseTextRetriever(
                databasesURL: unavailableDatabase,
                quranFileURL: quranFileURL ?? unavailableDatabase
            ),
            notes: [],
            noteService: NoteService(persistence: persistence, analytics: AnalyticsLibrarySpy()),
            canTag: canTag,
            canShowTafsir: canShowTafsir,
            canShareText: canShareText,
            canShareCard: canShareCard,
            shareLink: shareLink
        ))
    }

    private var hostLink: AyahShareLink {
        AyahShareLink(url: URL(string: "https://example.com/ayah/2/255")!, signature: "— via Host: https://example.com/ayah/2/255")
    }
}

private final class NotePersistenceSpy: NotePersistence {
    struct SetNoteCall: Equatable {
        let note: String?
        let verses: [VersePersistenceModel]
        let color: Int
    }

    private(set) var setNoteCall: SetNoteCall?

    func notes() -> AnyPublisher<[NotePersistenceModel], Never> {
        Just([]).eraseToAnyPublisher()
    }

    func setNote(
        _ note: String?,
        verses: [VersePersistenceModel],
        color: Int
    ) async throws -> NotePersistenceModel {
        setNoteCall = .init(note: note, verses: verses, color: color)
        return NotePersistenceModel(
            verses: Set(verses),
            modifiedDate: .distantPast,
            note: note,
            color: color
        )
    }

    func removeNotes(with verses: [VersePersistenceModel]) async throws -> [NotePersistenceModel] {
        []
    }
}

@MainActor
private final class ListenerSpy: AyahMenuListener {
    private(set) var didDismiss = false
    private(set) var sharedLines: [String]?
    private(set) var shownErrors: [Error] = []
    private(set) var taggedVerses: [AyahNumber]?
    private(set) var sharedCard: ShareableVerseCard?

    func dismissAyahMenu() {
        didDismiss = true
    }

    func playAudio(_ from: AyahNumber, to: AyahNumber?, repeatVerses: Bool) {}

    func shareText(_ lines: [String], in sourceView: UIView, at point: CGPoint) {
        sharedLines = lines
    }

    func showError(_ error: Error) {
        shownErrors.append(error)
    }

    func showTranslation(_ verses: [AyahNumber]) {}
    func showNoteEditor(for verses: [AyahNumber]) async {}
    func deleteNotes(in verses: [AyahNumber]) async {}
    var tafsirVerses: [AyahNumber]?

    func showTafsir(_ verses: [AyahNumber]) {
        tafsirVerses = verses
    }

    func tagVerses(_ verses: [AyahNumber]) {
        taggedVerses = verses
    }

    func shareCard(_ card: ShareableVerseCard) {
        sharedCard = card
    }
}
#endif
