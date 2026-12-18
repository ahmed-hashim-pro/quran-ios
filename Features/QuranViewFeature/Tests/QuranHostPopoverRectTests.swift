import UIKit
import XCTest
@testable import QuranViewFeature

final class QuranHostPopoverRectTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)

    func test_anAnchorInsideTheViewIsKept() {
        let anchor = CGRect(x: 100, y: 200, width: 40, height: 30)
        XCTAssertEqual(QuranView.popoverRect(for: anchor, in: bounds), anchor)
    }

    func test_anAnchorPartlyInsideIsCutToTheView() {
        let rect = QuranView.popoverRect(for: CGRect(x: 780, y: 580, width: 40, height: 40), in: bounds)
        XCTAssertEqual(rect, CGRect(x: 780, y: 580, width: 20, height: 20))
    }

    func test_anAnchorBelowTheViewAtTheLeftStaysAtTheLeftOnTheBottomEdge() {
        let rect = QuranView.popoverRect(for: CGRect(x: 30, y: 640, width: 40, height: 30), in: bounds)
        XCTAssertEqual(rect.minX, 50, accuracy: 1)
        XCTAssertEqual(rect.maxY, 600, accuracy: 1)
        XCTAssertTrue(bounds.contains(rect))
    }

    func test_anAnchorBelowTheViewAtTheRightStaysAtTheRight() {
        let rect = QuranView.popoverRect(for: CGRect(x: 760, y: 640, width: 60, height: 40), in: bounds)
        XCTAssertGreaterThan(rect.minX, 700)
        XCTAssertTrue(bounds.contains(rect))
    }
}
