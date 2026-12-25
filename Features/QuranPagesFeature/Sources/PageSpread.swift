//
//  PageSpread.swift
//
//

import QuranKit

/// The pages side by side in two-page mode.
public struct PageSpread: Identifiable, Equatable {
    let first: Page
    let second: Page?

    public var id: [Page] { pages }

    public var pages: [Page] {
        [first, second].compactMap { $0 }
    }

    static func spreads(of pages: [Page]) -> [PageSpread] {
        stride(from: 0, to: pages.count, by: 2).map {
            // Shemerly has an odd page count, so its last page stands alone. Every page is in one spread.
            PageSpread(first: pages[$0], second: $0 + 1 < pages.count ? pages[$0 + 1] : nil)
        }
    }

    /// The spread that holds the first selected page.
    public static func spread(showing selection: [Page], in pages: [Page]) -> PageSpread {
        let index = selection.first.flatMap { pages.firstIndex(of: $0) } ?? 0
        return spreads(of: pages)[index / 2]
    }
}
