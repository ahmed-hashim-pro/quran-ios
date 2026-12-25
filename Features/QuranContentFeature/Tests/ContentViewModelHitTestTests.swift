import AnalyticsFake
import AnnotationsService
import AppDependenciesFake
import CombineSchedulers
import QuranImageFeature
import QuranKit
import QuranPagesFeature
import QuranTextKit
import XCTest
@testable import QuranContentFeature
@testable import QuranTranslationFeature

@MainActor
final class ContentViewModelHitTestTests: XCTestCase {
    // MARK: Internal

    func testAHitOnAShownPageWinsOverAPreloadedNeighbour() {
        let sut = makeSUT(visible: [42], hits: [verse(249), verse(256)])

        XCTAssertEqual(sut.shownVerse(at: .zero), verse(256))
    }

    func testAHitOnAShownPageWinsOverAPreloadedNeighbourForWords() {
        let sut = makeSUT(visible: [42], hits: [verse(249), verse(256)])

        XCTAssertEqual(sut.shownWord(at: .zero), word(verse(256)))
    }

    func testAHitOnlyOnAHiddenPageIsNone() {
        let sut = makeSUT(visible: [42], hits: [verse(249)])

        XCTAssertNil(sut.shownVerse(at: .zero))
    }

    func testAHitOnlyOnAHiddenPageIsNoneForWords() {
        let sut = makeSUT(visible: [42], hits: [verse(249)])

        XCTAssertNil(sut.shownWord(at: .zero))
    }

    func testBothPagesOfASpreadCanBeHit() {
        let sut = makeSUT(visible: [41, 42], hits: [verse(249)])

        XCTAssertEqual(sut.shownVerse(at: .zero), verse(249))
    }

    func testBothPagesOfASpreadCanBeHitForWords() {
        let sut = makeSUT(visible: [41, 42], hits: [verse(249)])

        XCTAssertEqual(sut.shownWord(at: .zero), word(verse(249)))
    }

    func testTwoPagesHitThePairOfTheOnlyVisiblePageButNotTheNextSpread() {
        let sut = makeSUT(visible: [42], hits: [verse(249)], layout: .doublePage)

        XCTAssertEqual(sut.shownVerse(at: .zero), verse(249))

        sut.geometryActions = [actions(1, hitting: firstVerse(ofPage: 43))]

        XCTAssertNil(sut.shownVerse(at: .zero))
    }

    func testTwoPagesHitThePairOfTheOnlyVisiblePageButNotTheNextSpreadForWords() {
        let sut = makeSUT(visible: [42], hits: [verse(249)], layout: .doublePage)

        XCTAssertEqual(sut.shownWord(at: .zero), word(verse(249)))

        sut.geometryActions = [actions(1, hitting: firstVerse(ofPage: 43))]

        XCTAssertNil(sut.shownWord(at: .zero))
    }

    func testOnePageDoesNotPairPages() {
        let sut = makeSUT(visible: [42], hits: [verse(249), verse(256)], layout: .singlePage)

        XCTAssertEqual(sut.shownVerse(at: .zero), verse(256))
    }

    func testOnePageDoesNotPairPagesForWords() {
        let sut = makeSUT(visible: [42], hits: [verse(249), verse(256)], layout: .singlePage)

        XCTAssertEqual(sut.shownWord(at: .zero), word(verse(256)))
    }

    func testOnePageShowsOnlyTheFirstOfTwoStaleVisiblePages() {
        let sut = makeSUT(visible: [42, 43], hits: [firstVerse(ofPage: 43)], layout: .singlePage)

        XCTAssertNil(sut.shownVerse(at: .zero))
    }

    func testOnePageShowsOnlyTheFirstOfTwoStaleVisiblePagesForWords() {
        let sut = makeSUT(visible: [42, 43], hits: [firstVerse(ofPage: 43)], layout: .singlePage)

        XCTAssertNil(sut.shownWord(at: .zero))
    }

    func testASplitAyahIsPickedOnThePageThatDrawsIt() {
        let split = splitAyah()
        let sut = makeSUT(visible: [3], hits: [], quran: .hafsShemerly)
        sut.geometryActions = [actions(0, hitting: split, on: 3)]

        XCTAssertEqual(sut.shownVerse(at: .zero), split)
    }

    func testASplitAyahIsPickedOnThePageThatDrawsItForWords() {
        let split = splitAyah()
        let sut = makeSUT(visible: [3], hits: [], quran: .hafsShemerly)
        sut.geometryActions = [actions(0, hitting: split, on: 3)]

        XCTAssertEqual(sut.shownWord(at: .zero), word(split))
    }

    func testTheFirstHitWinsWithNoVisiblePages() {
        let sut = makeSUT(visible: [42], hits: [verse(249), verse(256)])
        sut.visiblePages = []

        XCTAssertEqual(sut.shownVerse(at: .zero), verse(249))
    }

    func testTheFirstHitWinsWithNoVisiblePagesForWords() {
        let sut = makeSUT(visible: [42], hits: [verse(249), verse(256)])
        sut.visiblePages = []

        XCTAssertEqual(sut.shownWord(at: .zero), word(verse(249)))
    }

    func testOnlyThePageOfTheLoneSpreadIsShown() {
        let sut = makeSUT(visible: [521], hits: [], layout: .doublePage, quran: .hafsShemerly)
        let hidden = firstVerse(ofPage: 520, of: .hafsShemerly)
        let shown = firstVerse(ofPage: 521, of: .hafsShemerly)
        sut.geometryActions = [actions(0, hitting: hidden)]

        XCTAssertEqual(sut.shownPages, [page(521, of: .hafsShemerly)])
        XCTAssertNil(sut.shownVerse(at: .zero))
        XCTAssertNil(sut.shownWord(at: .zero))

        sut.geometryActions.append(actions(1, hitting: shown))

        XCTAssertEqual(sut.shownVerse(at: .zero), shown)
        XCTAssertEqual(sut.shownWord(at: .zero), word(shown))
    }

    func testAnActionWithoutAPageIsJudgedByItsAyahsPage() {
        let sut = makeSUT(visible: [42], hits: [])
        sut.geometryActions = [unpagedActions(0, hitting: verse(249))]

        XCTAssertNil(sut.shownVerse(at: .zero))
        XCTAssertNil(sut.shownWord(at: .zero))

        sut.geometryActions.append(unpagedActions(1, hitting: verse(256)))

        XCTAssertEqual(sut.shownVerse(at: .zero), verse(256))
        XCTAssertEqual(sut.shownWord(at: .zero), word(verse(256)))
    }

    // MARK: Private

    private let service = VerseOverlayService()
    private let container = AppDependenciesFake()

    private func verse(_ ayah: Int) -> AyahNumber {
        AyahNumber(quran: .hafsMadani1405, sura: 2, ayah: ayah)!
    }

    private func page(_ number: Int, of quran: Quran = .hafsMadani1405) -> Page {
        Page(quran: quran, pageNumber: number)!
    }

    /// Shemerly starts 2:16 at the foot of page 3, while its page table puts it on page 4.
    private func splitAyah() -> AyahNumber {
        let ayah = AyahNumber(quran: .hafsShemerly, sura: 2, ayah: 16)!
        XCTAssertEqual(ayah.page.pageNumber, 4)
        return ayah
    }

    private func firstVerse(ofPage number: Int, of quran: Quran = .hafsMadani1405) -> AyahNumber {
        page(number, of: quran).firstVerse
    }

    private func word(_ verse: AyahNumber) -> Word {
        Word(verse: verse, wordNumber: 1)
    }

    /// The geometry of page `number`, or of the ayah's own page.
    private func actions(_ id: Int, hitting verse: AyahNumber, on number: Int? = nil) -> PageGeometryActions {
        let word = word(verse)
        let drawn = number.map { page($0, of: verse.quran) } ?? verse.page
        return PageGeometryActions(id: id, page: drawn, word: { _ in word }, verse: { _ in verse })
    }

    private func unpagedActions(_ id: Int, hitting verse: AyahNumber) -> PageGeometryActions {
        let word = word(verse)
        return PageGeometryActions(id: id, word: { _ in word }, verse: { _ in verse })
    }

    /// `hits` are what each loaded page answers, in the order the pages were collected.
    private func makeSUT(
        visible: [Int],
        hits: [AyahNumber],
        layout: PagingStrategy? = nil,
        quran: Quran = .hafsMadani1405
    ) -> ContentViewModel {
        let deps = ContentViewModel.Deps(
            analytics: AnalyticsLibrarySpy(),
            lastPageUpdater: LastPageUpdater(service: container.lastPageService()),
            quran: quran,
            overlayService: service,
            imageDataSourceBuilder: ContentImageBuilder(container: container, overlayService: service),
            translationDataSourceBuilder: ContentTranslationBuilder(container: container, overlayService: service)
        )
        let input = QuranInput(initialPage: page(visible[0], of: quran), lastPage: nil, navigationAyah: nil)
        let sut = ContentViewModel(deps: deps, input: input, scheduler: DispatchQueue.test.eraseToAnyScheduler())
        if let layout {
            sut.onPageContentAppear(pagingStrategy: layout)
        }
        sut.visiblePages = visible.map { page($0, of: quran) }
        sut.geometryActions = hits.enumerated().map { actions($0.offset, hitting: $0.element) }
        return sut
    }
}
