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

    // MARK: Private

    private let service = VerseOverlayService()
    private let container = AppDependenciesFake()

    private func verse(_ ayah: Int) -> AyahNumber {
        AyahNumber(quran: .hafsMadani1405, sura: 2, ayah: ayah)!
    }

    private func page(_ number: Int) -> Page {
        Quran.hafsMadani1405.pages[number - 1]
    }

    private func firstVerse(ofPage number: Int) -> AyahNumber {
        page(number).firstVerse
    }

    private func word(_ verse: AyahNumber) -> Word {
        Word(verse: verse, wordNumber: 1)
    }

    private func actions(_ id: Int, hitting verse: AyahNumber) -> PageGeometryActions {
        let word = word(verse)
        return PageGeometryActions(id: id, word: { _ in word }, verse: { _ in verse })
    }

    /// `hits` are what each loaded page answers, in the order the pages were collected.
    private func makeSUT(visible: [Int], hits: [AyahNumber], layout: PagingStrategy? = nil) -> ContentViewModel {
        let deps = ContentViewModel.Deps(
            analytics: AnalyticsLibrarySpy(),
            lastPageUpdater: LastPageUpdater(service: container.lastPageService()),
            quran: .hafsMadani1405,
            overlayService: service,
            imageDataSourceBuilder: ContentImageBuilder(container: container, overlayService: service),
            translationDataSourceBuilder: ContentTranslationBuilder(container: container, overlayService: service)
        )
        let input = QuranInput(initialPage: page(visible[0]), lastPage: nil, navigationAyah: nil)
        let sut = ContentViewModel(deps: deps, input: input, scheduler: DispatchQueue.test.eraseToAnyScheduler())
        if let layout {
            sut.onPageContentAppear(pagingStrategy: layout)
        }
        sut.visiblePages = visible.map(page)
        sut.geometryActions = hits.enumerated().map { actions($0.offset, hitting: $0.element) }
        return sut
    }
}
