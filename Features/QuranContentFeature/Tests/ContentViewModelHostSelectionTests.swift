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

    // MARK: Private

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

    private func placeInput(_ ayah: AyahNumber) -> QuranInput {
        QuranInput(initialPage: ayah.page, lastPage: nil, navigationAyah: ayah, selectsNavigationAyah: false)
    }

    private func actions(_ id: Int, hitting verse: AyahNumber) -> PageGeometryActions {
        let word = Word(verse: verse, wordNumber: 1)
        return PageGeometryActions(id: id, page: verse.page, word: { _ in word }, verse: { _ in verse })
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
