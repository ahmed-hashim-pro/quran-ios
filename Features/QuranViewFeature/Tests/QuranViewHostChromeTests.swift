import UIKit
import XCTest
@testable import QuranViewFeature

@MainActor
final class QuranViewHostChromeTests: XCTestCase {
    func test_showingTheBarsKeepsTheNavigationBarHidden() {
        let context = makeReader()
        context.sut.setBarsHidden(true)

        context.sut.setBarsHidden(false)
        XCTAssertTrue(context.sut.navigationBar.isHidden)

        context.sut.setBarsHidden(true, animated: true)
        context.sut.setBarsHidden(false, animated: true)
        XCTAssertTrue(context.sut.navigationBar.isHidden)
    }

    func test_theAudioBarAndTheStripStillHideAndShowWithTheBars() {
        let context = makeReader()
        XCTAssertFalse(context.strip.isHidden)
        XCTAssertTrue(context.sut.navigationBar.isHidden)

        context.sut.setBarsHidden(true)
        XCTAssertTrue(context.audioView.isHidden)
        XCTAssertTrue(context.strip.isHidden)

        context.sut.setBarsHidden(false)
        XCTAssertFalse(context.audioView.isHidden)
        XCTAssertFalse(context.strip.isHidden)
        XCTAssertTrue(context.sut.navigationBar.isHidden)
    }

    func test_theStripsTopIsTheSafeAreasTop() {
        let context = makeReader()

        XCTAssertGreaterThanOrEqual(context.sut.safeAreaInsets.top, 47)
        XCTAssertEqual(context.strip.frame.minY, context.sut.safeAreaInsets.top)
    }

    func test_aCardSetAtTheTopStartsEightPointsUnderTheSafeAreasTop_barsShownOrHidden() {
        let context = makeReader()
        let card = UIView()
        card.heightAnchor.constraint(equalToConstant: 72).isActive = true
        context.sut.setMemoriseBarView(card, atTop: true)
        context.window.layoutIfNeeded()
        XCTAssertEqual(card.frame.minY, context.sut.safeAreaInsets.top + 8)

        context.sut.setBarsHidden(true)
        context.window.layoutIfNeeded()
        XCTAssertEqual(card.frame.minY, context.sut.safeAreaInsets.top + 8)

        context.sut.setBarsHidden(false)
        context.window.layoutIfNeeded()
        XCTAssertEqual(card.frame.minY, context.sut.safeAreaInsets.top + 8)
    }

    func test_settingHidesOwnBarsHidesTheNavigationBarBeforeAnySetBarsHidden() {
        let sut = QuranView()
        XCTAssertFalse(sut.navigationBar.isHidden)

        sut.hidesOwnBars = true

        XCTAssertTrue(sut.navigationBar.isHidden)
    }

    func test_withoutHidesOwnBarsTheNavigationBarShows() {
        let sut = QuranView()
        sut.setBarsHidden(true)

        sut.setBarsHidden(false)

        XCTAssertFalse(sut.navigationBar.isHidden)
    }

    func test_theReadingModeBarIsNamedForTheUITests() {
        let sut = QuranView()
        let bar = UIView()

        sut.addReadingModeBarView(bar)

        XCTAssertEqual(bar.accessibilityIdentifier, "reader.readingModeBar")
        XCTAssertNil(sut.navigationBar.accessibilityIdentifier)
    }

    // MARK: Private

    private struct ReaderContext {
        let window: UIWindow
        let host: UIViewController
        let sut: QuranView
        let audioView: UIView
        let strip: UIView
    }

    private func makeReader() -> ReaderContext {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 47, left: 0, bottom: 0, right: 0)
        let sut = QuranView()
        sut.hidesOwnBars = true
        host.view = sut
        window.rootViewController = host
        window.makeKeyAndVisible()
        let audioView = UIView()
        audioView.heightAnchor.constraint(equalToConstant: 120).isActive = true
        sut.addAudioBannerView(audioView)
        let strip = UIView()
        strip.heightAnchor.constraint(equalToConstant: 40).isActive = true
        sut.addTranslationStripView(strip)
        sut.setTranslationStripShown(true)
        window.layoutIfNeeded()
        return ReaderContext(window: window, host: host, sut: sut, audioView: audioView, strip: strip)
    }
}
