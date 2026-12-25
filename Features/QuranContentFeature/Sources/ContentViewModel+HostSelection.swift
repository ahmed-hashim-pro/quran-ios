//
//  ContentViewModel+HostSelection.swift
//
//

import CoreGraphics
import QuranKit
import QuranPagesFeature

/// My Stream's Mac reader: the ayah the host has selected. Nothing happens unless `selectsForHost` is on.
extension ContentViewModel {
    // MARK: Public

    public var hostSelection: AyahNumber? {
        overlays.hostSelection
    }

    public func selectForHost(_ ayah: AyahNumber?) {
        guard selectsForHost, overlays.hostSelection != ayah else {
            return
        }
        overlays.hostSelection = ayah
    }

    // MARK: Internal

    /// Forgets the selection once no visible page shares its spread.
    func hostSelectionPagesChanged() {
        guard let page = hostSelection?.page, !visiblePages.contains(where: { sharesSpread($0, page) }) else {
            return
        }
        selectForHost(nil)
    }

    // MARK: Private

    private func sharesSpread(_ first: Page, _ second: Page) -> Bool {
        guard contentLayout?.pagingStrategy == .doublePage else {
            return first == second
        }
        // Paired as `QuranPaginationView` pairs them: by index in the reading's pages.
        let pages = deps.quran.pages
        return pages.firstIndex(of: first).map { $0 / 2 } == pages.firstIndex(of: second).map { $0 / 2 }
    }
}

/// Taps and holds, in every reader.
extension ContentViewModel {
    // MARK: Internal

    func shownWord(at point: CGPoint) -> Word? {
        firstShownHit({ $0.word(point) }, on: \.verse.page)
    }

    func shownVerse(at point: CGPoint) -> AyahNumber? {
        firstShownHit({ $0.verse(point) }, on: \.page)
    }

    // MARK: Private

    private func firstShownHit<Hit>(_ hit: (PageGeometryActions) -> Hit?, on page: (Hit) -> Page) -> Hit? {
        // A preloaded neighbour's recorded frame can overlap the shown page.
        let shown = contentLayout?.pagingStrategy == .singlePage ? Array(visiblePages.prefix(1)) : visiblePages
        for action in geometryActions {
            guard let found = hit(action) else {
                continue
            }
            // By the page that drew it: a split ayah's own page is the later one.
            let drawn = action.page ?? page(found)
            if shown.isEmpty || shown.contains(where: { sharesSpread($0, drawn) }) {
                return found
            }
        }
        return nil
    }
}
