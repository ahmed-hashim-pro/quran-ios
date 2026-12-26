#if !QURAN_SYNC
import AnalyticsFake
import AnnotationsService
import Combine
import QuranKit
import QuranResources
import QuranTextKit
import UIKit
import XCTest
@testable import AyahMenuFeature
@testable import NotePersistence

@MainActor
final class AyahMenuActionsTests: XCTestCase {
    // MARK: Internal

    override func setUp() async throws {
        try await super.setUp()
        originalQuranMode = QuranContentStatePreferences.shared.quranMode
        QuranContentStatePreferences.shared.quranMode = .arabic
        // A hostless test can't read the general pasteboard: the read waits for a permission nobody can give.
        pasteboard = UIPasteboard.withUniqueName()
    }

    override func tearDown() async throws {
        QuranContentStatePreferences.shared.quranMode = originalQuranMode
        UIPasteboard.remove(withName: pasteboard.name)
        try await super.tearDown()
    }

    func testPlayRunsTheMenusPlay() {
        let listener = ListenerSpy()
        let sut = AyahMenuActions(viewModel: makeViewModel(listener: listener))

        sut.play()

        XCTAssertEqual(listener.played, [.init(from: verse, to: nil, repeatVerses: false)])
    }

    func testShareTextSendsTheMenusLines() async throws {
        let listener = ListenerSpy()
        let viewModel = makeViewModel(listener: listener)
        await viewModel.share()
        let menuLines = try XCTUnwrap(listener.sharedLines)
        listener.sharedLines = nil

        await AyahMenuActions(viewModel: viewModel).shareText()

        XCTAssertEqual(listener.sharedLines, menuLines)
    }

    func testCopyWritesWhatTheMenuCopies() async throws {
        let viewModel = makeViewModel(listener: ListenerSpy())
        await viewModel.copy()
        let menuCopy = try XCTUnwrap(pasteboard.string)
        pasteboard.string = "not copied"

        await AyahMenuActions(viewModel: viewModel).copy()

        XCTAssertEqual(pasteboard.string, menuCopy)
    }

    func testTranslationIsAbsentInTranslationMode() {
        let sut = AyahMenuActions(viewModel: makeViewModel(listener: ListenerSpy()))
        XCTAssertTrue(sut.canShowTranslation)

        QuranContentStatePreferences.shared.quranMode = .translation

        XCTAssertFalse(sut.canShowTranslation)
    }

    func testWarshHasNoTextActions() async {
        pasteboard.string = "not copied"
        let listener = ListenerSpy()
        let sut = AyahMenuActions(viewModel: makeViewModel(listener: listener, canShareText: false))

        XCTAssertFalse(sut.canCopy)
        XCTAssertFalse(sut.canShareText)
        XCTAssertFalse(sut.canShareImage)
        await sut.copy()
        await sut.shareText()
        await sut.shareImage()

        XCTAssertEqual(pasteboard.string, "not copied")
        XCTAssertNil(listener.sharedLines)
        XCTAssertNil(listener.sharedCard)
        XCTAssertTrue(listener.shownErrors.isEmpty)
    }

    func testWithNoActionsMadeTheMenuOffersWhatItDid() {
        let listener = ListenerSpy()
        let sut = makeViewModel(listener: listener)

        XCTAssertFalse(sut.canTag)
        XCTAssertFalse(makeViewModel(listener: listener, canShareCard: false).canShareCard)
        XCTAssertFalse(makeViewModel(listener: listener, canShareText: false).canShareCard)
        sut.play()

        XCTAssertEqual(listener.played, [.init(from: verse, to: nil, repeatVerses: false)])
    }

    func testMakingActionsLeavesTheMenuAsItWas() {
        pasteboard.string = "not copied"
        let listener = ListenerSpy()

        _ = AyahMenuActions(viewModel: makeViewModel(listener: listener))

        XCTAssertEqual(listener.played, [])
        XCTAssertNil(listener.sharedLines)
        XCTAssertNil(listener.sharedCard)
        XCTAssertTrue(listener.shownErrors.isEmpty)
        XCTAssertEqual(pasteboard.string, "not copied")
    }

    // MARK: Private

    private var originalQuranMode = QuranContentStatePreferences.shared.quranMode
    private var pasteboard: UIPasteboard!
    private let verse = AyahNumber(quran: .hafsMadani1405, sura: 1, ayah: 1)!

    private func makeViewModel(
        listener: ListenerSpy,
        canShareText: Bool = true,
        canShareCard: Bool = true
    ) -> AyahMenuViewModel {
        let viewModel = AyahMenuViewModel(deps: .init(
            sourceView: UIView(),
            pointInView: .zero,
            verses: [verse],
            textRetriever: ShareableVerseTextRetriever(
                databasesURL: URL(fileURLWithPath: "/tmp/unavailable-quran-database"),
                quranFileURL: QuranResources.quranUthmaniV2Database
            ),
            notes: [],
            noteService: NoteService(persistence: EmptyNotePersistence(), analytics: AnalyticsLibrarySpy()),
            canShareText: canShareText,
            canShareCard: canShareCard,
            pasteboard: pasteboard
        ))
        viewModel.listener = listener
        return viewModel
    }
}

private struct EmptyNotePersistence: NotePersistence {
    func notes() -> AnyPublisher<[NotePersistenceModel], Never> {
        Just([]).eraseToAnyPublisher()
    }

    func setNote(_ note: String?, verses: [VersePersistenceModel], color: Int) async throws -> NotePersistenceModel {
        NotePersistenceModel(verses: Set(verses), modifiedDate: .distantPast, note: note, color: color)
    }

    func removeNotes(with verses: [VersePersistenceModel]) async throws -> [NotePersistenceModel] {
        []
    }
}

@MainActor
private final class ListenerSpy: AyahMenuListener {
    struct Play: Equatable {
        let from: AyahNumber
        let to: AyahNumber?
        let repeatVerses: Bool
    }

    private(set) var played: [Play] = []
    var sharedLines: [String]?
    private(set) var sharedCard: ShareableVerseCard?
    private(set) var shownErrors: [Error] = []

    func dismissAyahMenu() {}

    func playAudio(_ from: AyahNumber, to: AyahNumber?, repeatVerses: Bool) {
        played.append(Play(from: from, to: to, repeatVerses: repeatVerses))
    }

    func shareText(_ lines: [String], in sourceView: UIView, at point: CGPoint) {
        sharedLines = lines
    }

    func showError(_ error: Error) {
        shownErrors.append(error)
    }

    func shareCard(_ card: ShareableVerseCard) {
        sharedCard = card
    }

    func showTranslation(_ verses: [AyahNumber]) {}
    func showNoteEditor(for verses: [AyahNumber]) async {}
    func deleteNotes(in verses: [AyahNumber]) async {}
}
#endif
