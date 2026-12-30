import UIKit
import XCTest
@testable import UIx

@MainActor
final class TwoLineNavigationTitleViewTests: XCTestCase {
    func test_aTitleSetAfterTheBarIsLaidOut_staysBetweenItsButtons_inBothDirections() {
        for direction in [UISemanticContentAttribute.forceLeftToRight, .forceRightToLeft] {
            let (bar, title) = makeBar(direction)

            title.firstLine = "Al-Baqarah"
            title.secondLine = "Page 3, Juz' 1 · Classic"
            settle(bar)

            let lines = labels(in: title)
            XCTAssertEqual(lines.map(\.text), ["Al-Baqarah", "Page 3, Juz' 1 · Classic"])
            let buttons = buttons(in: bar, except: title)
            XCTAssertEqual(buttons.count, 4)
            for line in lines {
                let frame = line.convert(line.bounds, to: bar)
                XCTAssertGreaterThan(frame.width, 0)
                XCTAssertTrue(bar.bounds.contains(frame), "\(frame) leaves the bar")
                for button in buttons {
                    XCTAssertFalse(button.insetBy(dx: 1, dy: 0).intersects(frame), "\(line.text ?? "") covers a button")
                }
            }
        }
    }

    func test_aLineTooLongForItsRoom_staysOneLineInsideIt() {
        let title = TwoLineNavigationTitleView(firstLineFont: .boldSystemFont(ofSize: 15), secondLineFont: .systemFont(ofSize: 15))
        title.firstLine = "Al-Baqarah"
        title.secondLine = "Page 3, Juz' 1 · Classic, and a print with a very long name"
        title.frame = CGRect(x: 0, y: 0, width: 120, height: 44)
        title.layoutIfNeeded()

        let lines = labels(in: title)
        XCTAssertEqual(lines.count, 2)
        for line in lines {
            XCTAssertEqual(line.numberOfLines, 1)
            XCTAssertTrue(title.bounds.contains(line.convert(line.bounds, to: title)))
        }
    }

    // MARK: Private

    private var window: UIWindow?

    private func makeBar(_ direction: UISemanticContentAttribute) -> (UINavigationBar, TwoLineNavigationTitleView) {
        let title = TwoLineNavigationTitleView(firstLineFont: .boldSystemFont(ofSize: 15), secondLineFont: .systemFont(ofSize: 15, weight: .light))
        let screen = UIViewController()
        let item = screen.navigationItem
        item.titleView = title
        item.leftBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"), style: .plain, target: nil, action: nil)
        item.rightBarButtonItems = ["ellipsis.circle", "globe", "bookmark"].map {
            UIBarButtonItem(image: UIImage(systemName: $0), style: .plain, target: nil, action: nil)
        }
        let navigation = UINavigationController(rootViewController: screen)
        let bar = navigation.navigationBar
        bar.semanticContentAttribute = direction
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = navigation
        window.isHidden = false
        self.window = window
        settle(bar)
        return (bar, title)
    }

    private func settle(_ bar: UINavigationBar) {
        bar.setNeedsLayout()
        bar.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
    }

    private func labels(in view: UIView) -> [UILabel] {
        view.subviews.flatMap { ($0 as? UILabel).map { [$0] } ?? labels(in: $0) }
    }

    private func buttons(in bar: UINavigationBar, except title: UIView) -> [CGRect] {
        func controls(_ view: UIView) -> [UIView] {
            view === title ? [] : view is UIControl && !title.isDescendant(of: view) ? [view] : view.subviews.flatMap(controls)
        }
        return controls(bar).map { $0.convert($0.bounds, to: bar) }
    }
}
