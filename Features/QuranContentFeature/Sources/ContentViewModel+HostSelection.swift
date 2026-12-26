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

    /// The pages on screen; with two, the whole spread, whichever of its pages is recorded.
    public var shownPages: [Page] {
        switch contentLayout?.pagingStrategy {
        case .doublePage where !visiblePages.isEmpty:
            PageSpread.spread(showing: visiblePages, in: deps.quran.pages).pages
        case .singlePage:
            Array(visiblePages.prefix(1))
        default:
            visiblePages
        }
    }

    /// The selection's own page when shown, or else the shown page where it opens.
    public var hostSelectionPage: Page? {
        guard let ayah = hostSelection else {
            return nil
        }
        let drawing = shownPagesDrawing(ayah)
        return drawing.contains(ayah.page) ? ayah.page : drawing.first ?? ayah.page
    }

    // MARK: Internal

    /// The shown pages that are the ayah's own or that draw words of it, as a split ayah's earlier page does.
    func shownPagesDrawing(_ ayah: AyahNumber) -> [Page] {
        shownPages.filter { page in
            page == ayah.page || geometryActions.contains { action in
                guard action.page == page, let frame = action.verseFrame(ayah) else {
                    return false
                }
                return !frame.isNull
            }
        }
    }

    /// Forgets the selection once no shown page draws it.
    func hostSelectionPagesChanged() {
        guard let hostSelection, shownPagesDrawing(hostSelection).isEmpty else {
            return
        }
        selectForHost(nil)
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
        let shown = shownPages
        for action in geometryActions {
            guard let found = hit(action) else {
                continue
            }
            // By the page that drew it: a split ayah's own page is the later one.
            let drawn = action.page ?? page(found)
            if shown.isEmpty || shown.contains(drawn) {
                return found
            }
        }
        return nil
    }
}
