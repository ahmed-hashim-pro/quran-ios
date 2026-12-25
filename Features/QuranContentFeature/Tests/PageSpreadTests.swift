import QuranKit
import SwiftUI
import UIKit
import XCTest
@testable import QuranPagesFeature

/// Here because QuranPagesFeature has no test target of its own.
@MainActor
final class PageSpreadTests: XCTestCase {
    func testAnOddPrintsLastSpreadHoldsItsPageAlone() {
        let pages = Quran.hafsShemerly.pages

        let spreads = PageSpread.spreads(of: pages)

        XCTAssertEqual(pages.count, 521)
        XCTAssertEqual(spreads.count, 261)
        XCTAssertEqual(spreads[259].pages, [pages[518], pages[519]])
        XCTAssertEqual(spreads[260].pages, [pages[520]])
    }

    func testAnEvenPrintPairsEveryPage() {
        let pages = Quran.hafsMadani1405.pages

        let spreads = PageSpread.spreads(of: pages)

        XCTAssertEqual(spreads.count, 302)
        XCTAssertTrue(spreads.allSatisfy { $0.second != nil })
        XCTAssertEqual(spreads.flatMap(\.pages), pages)
    }

    func testEverySpreadsOwnPagesSelectIt() {
        let odd = Quran.hafsShemerly.pages
        XCTAssertEqual(PageSpread.spread(showing: [odd[519]], in: odd).pages, [odd[518], odd[519]])
        XCTAssertEqual(PageSpread.spread(showing: [odd[520]], in: odd).pages, [odd[520]])

        for pages in [odd, Quran.hafsMadani1405.pages] {
            for spread in PageSpread.spreads(of: pages) {
                for page in spread.pages {
                    XCTAssertEqual(PageSpread.spread(showing: [page], in: pages), spread)
                }
                XCTAssertEqual(PageSpread.spread(showing: spread.pages, in: pages), spread)
            }
        }
    }

    func testTheLonePageIsLaidOutWhereAnOddPageIsInEverySpread() {
        let pages = Quran.hafsShemerly.pages

        let paired = frames(of: PageSpread(first: pages[518], second: pages[519]))
        let lone = frames(of: PageSpread(first: pages[520], second: nil))

        XCTAssertEqual(lone[pages[520]], paired[pages[518]])
    }

    // MARK: Private

    /// Where a spread's row, laid out right to left as the pager lays it, puts each page.
    private func frames(of spread: PageSpread) -> [Page: CGRect] {
        let recorder = FrameRecorder()
        let row = PageSpreadRow(spread: spread) { page in
            GeometryReader { geometry in
                Color.red.onAppear { recorder.frames[page] = geometry.frame(in: .global) }
            }
        }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1000, height: 600))
        window.rootViewController = UIHostingController(rootView: row.environment(\.layoutDirection, .rightToLeft))
        window.isHidden = false
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        window.isHidden = true
        XCTAssertEqual(recorder.frames.count, spread.pages.count)
        return recorder.frames
    }
}

private final class FrameRecorder {
    var frames: [Page: CGRect] = [:]
}
