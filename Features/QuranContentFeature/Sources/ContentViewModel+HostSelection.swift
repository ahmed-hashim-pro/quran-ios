//
//  ContentViewModel+HostSelection.swift
//
//

import QuranKit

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
