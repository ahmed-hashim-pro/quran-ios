//
//  QuranView+HostChrome.swift
//  QuranEngine
//

import UIKit

extension QuranView {
    func position(for bar: UIBarPositioning) -> UIBarPosition {
        .topAttached
    }
}

extension QuranView {
    /// Where the More menu's popover points: the host's anchor, or the nearest spot of the view when the anchor lies
    /// outside it (the host's bar sits under the reader), so the menu opens beside the button it came from.
    static func popoverRect(for anchor: CGRect, in bounds: CGRect) -> CGRect {
        let inside = anchor.intersection(bounds)
        if !inside.isNull, inside.width > 0, inside.height > 0 {
            return inside
        }
        let x = min(max(anchor.midX, bounds.minX), bounds.maxX - 1)
        let y = min(max(anchor.midY, bounds.minY), bounds.maxY - 1)
        return CGRect(x: x, y: y, width: 1, height: 1)
    }
}
