import AnalyticsFake
import AnnotationsService
import AppDependenciesFake
import CombineSchedulers
import CoreGraphics
import QuranImageFeature
import QuranKit
import QuranPagesFeature
import QuranTextKit
import UIKit
import XCTest
@testable import QuranContentFeature
@testable import QuranTranslationFeature

@MainActor
final class ContentViewModelHostSelectionTests: XCTestCase {
    // MARK: Internal

    func testAnOpeningThatNamesItsAyahAsksToSelectIt() {
        let input = QuranInput(initialPage: verse(256).page, lastPage: nil, navigationAyah: verse(256))

        XCTAssertEqual(input.selectedOnOpening, verse(256))
    }

    func testAnOpeningAtAPlaceAsksForNoSelection() {
        let input = placeInput(verse(256))

        XCTAssertNil(input.selectedOnOpening)
        XCTAssertEqual(input.navigationAyah, verse(256))
    }

    func testAnOpeningAtAPlaceStillTurnsToItAndHighlightsIt() {
        let input = placeInput(verse(256))
        let sut = makeSUT(visible: [42], hits: [], input: input)
        sut.selectsForHost = true

        sut.selectForHost(input.selectedOnOpening)

        XCTAssertEqual(sut.overlays.navigationTarget, verse(256))
        XCTAssertEqual(sut.overlays.navigationHighlight, verse(256))
        XCTAssertNil(sut.hostSelection)
    }

    func testNavigatingWithoutSelectingTurnsAndKeepsNoSelection() {
        let sut = makeSUT(visible: [1], hits: [])
        sut.selectsForHost = true

        sut.navigate(to: verse(256), selecting: false)

        XCTAssertEqual(sut.visiblePages, [verse(256).page])
        XCTAssertEqual(sut.overlays.navigationTarget, verse(256))
        XCTAssertNil(sut.hostSelection)
    }

    func testNavigatingWithoutSelectingForgetsASelectionOnAnotherPage() {
        let sut = makeSUT(visible: [42], hits: [])
        sut.selectsForHost = true
        sut.selectForHost(verse(256))

        sut.navigate(to: firstVerse(ofPage: 50), selecting: false)

        XCTAssertNil(sut.hostSelection)
    }

    func testNavigatingStillSelectsByDefault() {
        let sut = makeSUT(visible: [1], hits: [])
        sut.selectsForHost = true

        sut.navigate(to: verse(256))

        XCTAssertEqual(sut.hostSelection, verse(256))
    }

    func testWithoutTheHostNavigatingIsAsBefore() {
        let quiet = makeSUT(visible: [1], hits: [])
        let plain = makeSUT(visible: [1], hits: [])

        quiet.navigate(to: verse(256), selecting: false)
        plain.navigate(to: verse(256))

        XCTAssertEqual(quiet.overlays, plain.overlays)
        XCTAssertEqual(quiet.visiblePages, plain.visiblePages)
        XCTAssertNil(plain.hostSelection)
    }

    func testTheFrameCoversBothPagesOfTheSpreadAfterAJump() {
        let sut = makeSUT(visible: [4], hits: [], layout: .doublePage)
        sut.geometryActions = [framing(3, left), framing(4, right)]

        XCTAssertEqual(sut.shownPages, [page(3), page(4)])
        XCTAssertEqual(sut.frame(ofAyahsFrom: firstVerse(ofPage: 3), to: firstVerse(ofPage: 4)), left.union(right))
    }

    func testWithOnePageTheFrameReadsOnlyThatPage() {
        let sut = makeSUT(visible: [4], hits: [], layout: .singlePage)
        sut.geometryActions = [framing(3, left), framing(4, right)]

        XCTAssertEqual(sut.frame(ofAyahsFrom: firstVerse(ofPage: 3), to: firstVerse(ofPage: 4)), right)
    }

    func testBeforeThePagesAppearTheFrameReadsTheVisiblePages() {
        let sut = makeSUT(visible: [4], hits: [])
        sut.geometryActions = [framing(3, left), framing(4, right)]

        XCTAssertEqual(sut.frame(ofAyahsFrom: firstVerse(ofPage: 3), to: firstVerse(ofPage: 4)), right)
    }

    func testASplitAyahSelectedOnItsOpeningIsKeptThere() {
        let sut = makeSplitSUT(visible: [3], layout: .singlePage)
        sut.geometryActions = [drawing(split, on: 3)]
        sut.selectForHost(split)

        sut.visiblePages = [shemerly(3)]

        XCTAssertEqual(sut.hostSelection, split)
        XCTAssertEqual(sut.hostSelectionPage, shemerly(3))
    }

    func testASplitAyahIsKeptOnTurningBackToItsOpening() {
        let sut = makeSplitSUT(visible: [4], layout: .singlePage)
        sut.geometryActions = [drawing(split, on: 3)]
        sut.selectForHost(split)

        sut.visiblePages = [shemerly(3)]

        XCTAssertEqual(sut.hostSelection, split)
        XCTAssertEqual(sut.hostSelectionPage, shemerly(3))

        sut.visiblePages = [shemerly(4)]
        sut.geometryActions = []
        sut.visiblePages = [shemerly(3)]

        XCTAssertNil(sut.hostSelection)
        XCTAssertNil(sut.hostSelectionPage)
    }

    func testASplitAyahsPageIsItsOwnWhenBothAreShown() {
        let sut = makeSplitSUT(visible: [3, 4], layout: .doublePage)
        sut.geometryActions = [drawing(split, on: 3)]
        sut.selectForHost(split)

        XCTAssertEqual(sut.shownPages, [shemerly(3), shemerly(4)])
        XCTAssertEqual(sut.hostSelectionPage, shemerly(4))
    }

    func testWithoutTheHostNothingIsSelectedOrCleared() {
        let sut = makeSUT(visible: [4], hits: [], layout: .singlePage, quran: .hafsShemerly)
        let plain = makeSUT(visible: [4], hits: [], layout: .singlePage, quran: .hafsShemerly)
        sut.geometryActions = [drawing(split, on: 3)]

        sut.selectForHost(split)
        for number in [3, 5] {
            sut.visiblePages = [shemerly(number)]
            plain.visiblePages = [shemerly(number)]
        }

        XCTAssertEqual(sut.overlays, plain.overlays)
        XCTAssertNil(sut.hostSelectionPage)
    }

    func testNarrowingToOnePageClearsASelectionOnThePageThatLeft() {
        let sut = makeSUT(visible: [3, 4], hits: [], layout: .doublePage)
        sut.selectsForHost = true
        let selected = secondVerse(ofPage: 4)
        sut.selectForHost(selected)
        XCTAssertEqual(sut.hostSelection, selected)

        sut.onPageContentAppear(pagingStrategy: .singlePage)

        XCTAssertNil(sut.hostSelection)
    }

    func testNarrowingKeepsASelectionOnThePageThatStays() {
        let sut = makeSUT(visible: [3, 4], hits: [], layout: .doublePage)
        sut.selectsForHost = true
        let selected = secondVerse(ofPage: 3)
        sut.selectForHost(selected)

        sut.onPageContentAppear(pagingStrategy: .singlePage)

        XCTAssertEqual(sut.shownPages, [page(3)])
        XCTAssertEqual(sut.hostSelection, selected)
    }

    func testWideningKeepsTheSelection() {
        let sut = makeSUT(visible: [4], hits: [], layout: .singlePage)
        sut.selectsForHost = true
        let selected = secondVerse(ofPage: 4)
        sut.selectForHost(selected)

        sut.onPageContentAppear(pagingStrategy: .doublePage)

        XCTAssertEqual(sut.shownPages, [page(3), page(4)])
        XCTAssertEqual(sut.hostSelection, selected)
    }

    func testAChangedLayoutTellsTheHostsListenerOnce() {
        let listener = ContentListenerSpy()
        let sut = makeSUT(visible: [4], hits: [])
        sut.selectsForHost = true
        sut.listener = listener

        sut.onPageContentAppear(pagingStrategy: .singlePage)
        sut.onPageContentAppear(pagingStrategy: .singlePage)
        XCTAssertEqual(listener.pageChanges, 0)

        sut.onPageContentAppear(pagingStrategy: .doublePage)
        sut.onPageContentAppear(pagingStrategy: .doublePage)

        XCTAssertEqual(listener.pageChanges, 1)
    }

    func testNarrowingWithoutTheHostChangesNoOverlay() {
        let listener = ContentListenerSpy()
        let sut = makeSUT(visible: [3, 4], hits: [], layout: .doublePage)
        sut.listener = listener
        sut.selectForHost(secondVerse(ofPage: 4))
        let before = sut.overlays

        sut.onPageContentAppear(pagingStrategy: .singlePage)

        XCTAssertEqual(sut.overlays, before)
        XCTAssertEqual(listener.pageChanges, 0)
    }

    // MARK: Private

    /// Shemerly starts 2:16 at the foot of page 3, while its page table puts it on page 4.
    private let split = AyahNumber(quran: .hafsShemerly, sura: 2, ayah: 16)!

    private let left = CGRect(x: 0, y: 10, width: 40, height: 20)
    private let right = CGRect(x: 100, y: 50, width: 40, height: 20)

    private let container = AppDependenciesFake()

    private func verse(_ ayah: Int) -> AyahNumber {
        AyahNumber(quran: .hafsMadani1405, sura: 2, ayah: ayah)!
    }

    private func page(_ number: Int, of quran: Quran = .hafsMadani1405) -> Page {
        Page(quran: quran, pageNumber: number)!
    }

    private func firstVerse(ofPage number: Int, of quran: Quran = .hafsMadani1405) -> AyahNumber {
        page(number, of: quran).firstVerse
    }

    private func secondVerse(ofPage number: Int) -> AyahNumber {
        let verse = firstVerse(ofPage: number).next!
        XCTAssertEqual(verse.page, page(number))
        return verse
    }

    private func placeInput(_ ayah: AyahNumber) -> QuranInput {
        QuranInput(initialPage: ayah.page, lastPage: nil, navigationAyah: ayah, selectsNavigationAyah: false)
    }

    private func actions(_ id: Int, hitting verse: AyahNumber) -> PageGeometryActions {
        let word = Word(verse: verse, wordNumber: 1)
        return PageGeometryActions(id: id, page: verse.page, word: { _ in word }, verse: { _ in verse })
    }

    private func framing(_ number: Int, _ rect: CGRect) -> PageGeometryActions {
        let drawn = page(number)
        return PageGeometryActions(
            id: number,
            page: drawn,
            word: { _ in nil },
            verse: { _ in nil },
            verseFrame: { $0.page == drawn ? rect : nil }
        )
    }

    private func shemerly(_ number: Int) -> Page {
        page(number, of: .hafsShemerly)
    }

    private func drawing(_ verse: AyahNumber, on number: Int) -> PageGeometryActions {
        let frame = left
        return PageGeometryActions(
            id: number,
            page: shemerly(number),
            word: { _ in nil },
            verse: { _ in nil },
            verseFrame: { $0 == verse ? frame : nil }
        )
    }

    private func makeSplitSUT(visible: [Int], layout: PagingStrategy) -> ContentViewModel {
        let sut = makeSUT(visible: visible, hits: [], layout: layout, quran: .hafsShemerly)
        sut.selectsForHost = true
        return sut
    }

    /// `hits` are what each loaded page answers, in the order the pages were collected.
    private func makeSUT(
        visible: [Int],
        hits: [AyahNumber],
        layout: PagingStrategy? = nil,
        quran: Quran = .hafsMadani1405,
        input: QuranInput? = nil
    ) -> ContentViewModel {
        let service = VerseOverlayService()
        let deps = ContentViewModel.Deps(
            analytics: AnalyticsLibrarySpy(),
            lastPageUpdater: LastPageUpdater(service: container.lastPageService()),
            quran: quran,
            overlayService: service,
            imageDataSourceBuilder: ContentImageBuilder(container: container, overlayService: service),
            translationDataSourceBuilder: ContentTranslationBuilder(container: container, overlayService: service)
        )
        let input = input ?? QuranInput(initialPage: page(visible[0], of: quran), lastPage: nil, navigationAyah: nil)
        let sut = ContentViewModel(deps: deps, input: input, scheduler: DispatchQueue.test.eraseToAnyScheduler())
        if let layout {
            sut.onPageContentAppear(pagingStrategy: layout)
        }
        sut.visiblePages = visible.map { page($0, of: quran) }
        sut.geometryActions = hits.enumerated().map { actions($0.offset, hitting: $0.element) }
        return sut
    }
}

@MainActor
private final class ContentListenerSpy: ContentListener {
    private(set) var pageChanges = 0

    func userWillBeginDragScroll() {}

    func contentViewDidChangeVisiblePage() {
        pageChanges += 1
    }

    func presentAyahMenu(in sourceView: UIView, at point: CGPoint, verses: [AyahNumber]) {}

    func pressUsed(on word: Word?, began: Bool) -> Bool {
        false
    }

    func presentReadingBookmarkMenu(for page: Page, in sourceView: UIView, at rect: CGRect) {}
}
