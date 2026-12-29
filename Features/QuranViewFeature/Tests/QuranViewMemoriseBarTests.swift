import UIKit
import XCTest
@testable import QuranViewFeature

@MainActor
final class QuranViewMemoriseBarTests: XCTestCase {
    func test_sitsEightPointsAboveTheReadingModesWhileTheBarsShow() {
        let context = makeReader()

        XCTAssertEqual(context.memoriseBar.frame.maxY, context.readingModeBar.frame.minY - 8)
    }

    func test_dropsNearTheFootWhenTheBarsHide() {
        let context = makeReader()

        context.sut.setBarsHidden(true)
        context.window.layoutIfNeeded()

        XCTAssertEqual(context.memoriseBar.frame.maxY, context.sut.bounds.maxY - context.sut.safeAreaInsets.bottom - 24)
    }

    func test_comesBackAboveTheReadingModesWhenTheBarsShowAgain() {
        let context = makeReader()
        context.sut.setBarsHidden(true)
        context.window.layoutIfNeeded()

        context.sut.setBarsHidden(false)
        context.window.layoutIfNeeded()

        XCTAssertEqual(context.memoriseBar.frame.maxY, context.readingModeBar.frame.minY - 8)
    }

    func test_staysAboveVoiceFollowsPillWithTheBarsHidden() {
        let context = makeReader()
        let pill = UIView()
        let pillHeight = pill.heightAnchor.constraint(equalToConstant: 0)
        pillHeight.isActive = true
        context.sut.addVoiceFollowView(pill)
        context.sut.setBarsHidden(true)
        context.window.layoutIfNeeded()
        let foot = context.sut.bounds.maxY - context.sut.safeAreaInsets.bottom - 24
        XCTAssertEqual(context.memoriseBar.frame.maxY, foot, "An empty overlay leaves the bar at the foot")

        pillHeight.constant = 100
        context.window.layoutIfNeeded()

        XCTAssertEqual(context.memoriseBar.frame.maxY, pill.frame.minY - 8)
    }

    func test_leavesVoiceFollowsPillItsOwnHeight() {
        final class Pill: UIView {
            override var intrinsicContentSize: CGSize { CGSize(width: 240, height: 64) }
        }
        let context = makeReader()
        let pill = Pill()
        context.sut.addVoiceFollowView(pill)
        context.sut.setBarsHidden(true)
        context.window.layoutIfNeeded()

        XCTAssertEqual(pill.frame.height, 64, "The bar's pull to the foot must not squeeze the pill")
        XCTAssertEqual(context.memoriseBar.frame.maxY, pill.frame.minY - 8)
    }

    func test_spansTheReadableWidth() {
        let context = makeReader()

        XCTAssertEqual(context.memoriseBar.frame.minX, context.sut.readableContentGuide.layoutFrame.minX)
        XCTAssertEqual(context.memoriseBar.frame.width, context.sut.readableContentGuide.layoutFrame.width)
    }

    func test_settingNoBar_removesIt() {
        let context = makeReader()

        XCTAssertTrue(context.sut.memoriseBarView === context.memoriseBar)
        context.sut.setMemoriseBarView(nil)

        XCTAssertNil(context.memoriseBar.superview)
        XCTAssertNil(context.sut.memoriseBarView)
    }

    // MARK: Private

    private struct ReaderContext {
        let window: UIWindow
        let sut: QuranView
        let readingModeBar: UIView
        let memoriseBar: UIView
    }

    private func makeReader() -> ReaderContext {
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
        let memoriseBar = UIView()
        memoriseBar.heightAnchor.constraint(equalToConstant: 72).isActive = true
        sut.setMemoriseBarView(memoriseBar)
        window.layoutIfNeeded()
        return ReaderContext(window: window, sut: sut, readingModeBar: readingModeBar, memoriseBar: memoriseBar)
    }
}
