import UIKit
import XCTest
@testable import QuranViewFeature

@MainActor
final class QuranViewTeachBarTests: XCTestCase {
    func test_atTheTop_sitsBelowTheNavigationBarWhileTheBarsShow() {
        let context = makeReader()

        XCTAssertEqual(context.bar.frame.minY, context.sut.navigationBar.frame.maxY + 8)
    }

    func test_atTheTop_risesNearTheTopOfThePageWhenTheBarsHide() {
        let context = makeReader()

        context.sut.setBarsHidden(true)
        context.window.layoutIfNeeded()

        XCTAssertEqual(context.bar.frame.minY, context.sut.safeAreaInsets.top + 8)
    }

    func test_atTheTop_comesBackBelowTheNavigationBarWhenTheBarsShowAgain() {
        let context = makeReader()
        context.sut.setBarsHidden(true)
        context.window.layoutIfNeeded()

        context.sut.setBarsHidden(false)
        context.window.layoutIfNeeded()

        XCTAssertEqual(context.bar.frame.minY, context.sut.navigationBar.frame.maxY + 8)
    }

    func test_atTheTop_spansTheReadableWidth() {
        let context = makeReader()

        XCTAssertEqual(context.bar.frame.minX, context.sut.readableContentGuide.layoutFrame.minX)
        XCTAssertEqual(context.bar.frame.width, context.sut.readableContentGuide.layoutFrame.width)
    }

    func test_atTheFoot_staysAboveTheReadingModesAsMemoriseDoes() {
        let context = makeReader(atTop: false)

        XCTAssertEqual(context.bar.frame.maxY, context.readingModeBar.frame.minY - 8)
    }

    func test_movingFromTheFootToTheTop_leavesOnlyTheTopPlacement() {
        let context = makeReader(atTop: false)
        let bar = UIView()
        bar.heightAnchor.constraint(equalToConstant: 72).isActive = true

        context.sut.setMemoriseBarView(bar, atTop: true)
        context.window.layoutIfNeeded()

        XCTAssertNil(context.bar.superview)
        XCTAssertEqual(bar.frame.minY, context.sut.navigationBar.frame.maxY + 8)
    }

    // MARK: Private

    private struct ReaderContext {
        let window: UIWindow
        let sut: QuranView
        let readingModeBar: UIView
        let bar: UIView
    }

    private func makeReader(atTop: Bool = true) -> ReaderContext {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let sut = QuranView()
        sut.frame = window.bounds
        window.addSubview(sut)
        let audioView = UIView()
        audioView.heightAnchor.constraint(equalToConstant: 120).isActive = true
        sut.addAudioBannerView(audioView)
        let readingModeBar = UIView()
        readingModeBar.heightAnchor.constraint(equalToConstant: 44).isActive = true
        sut.addReadingModeBarView(readingModeBar)
        let bar = UIView()
        bar.heightAnchor.constraint(equalToConstant: 72).isActive = true
        sut.setMemoriseBarView(bar, atTop: atTop)
        window.layoutIfNeeded()
        return ReaderContext(window: window, sut: sut, readingModeBar: readingModeBar, bar: bar)
    }
}
