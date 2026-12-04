//
//  MemoriseBarSlot.swift
//  QuranEngine
//

import UIKit
import UIx

/// Where My Stream's Memorise lays its step bar, as Android's HifzBar: just above the reader's controls while they
/// show and above voice follow's pill and hint, else near the foot of the page.
@MainActor
final class MemoriseBarSlot {
    // MARK: Internal

    static let barsSpacing: CGFloat = 8
    static let bottomSpacing: CGFloat = 24

    private(set) var view: UIView?

    /// Puts `view` in `container` in place of the one before; nil leaves the slot empty.
    func setView(_ view: UIView?, in container: UIView) {
        self.view?.removeFromSuperview()
        aboveBars = nil
        aboveVoiceFollow = nil
        self.view = view
        guard let view else {
            return
        }
        container.addAutoLayoutSubview(view)
        let safeArea = container.safeAreaLayoutGuide
        let readable = container.readableContentGuide
        let lowest = view.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor, constant: -Self.bottomSpacing)
        lowest.priority = .defaultHigh
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: readable.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: readable.trailingAnchor),
            view.bottomAnchor.constraint(lessThanOrEqualTo: safeArea.bottomAnchor, constant: -Self.bottomSpacing),
            lowest,
        ])
    }

    /// Keeps the bar above `barsTop` while `barsShown`, and above `voiceFollow`, whose empty overlay has no height.
    func pin(barsTop: UIView?, barsShown: Bool, voiceFollow: UIView?) {
        guard let view else {
            return
        }
        aboveBars = barsTop.map {
            view.bottomAnchor.constraint(lessThanOrEqualTo: $0.topAnchor, constant: -Self.barsSpacing)
        }
        aboveBars?.isActive = barsShown
        aboveVoiceFollow = voiceFollow.map {
            view.bottomAnchor.constraint(lessThanOrEqualTo: $0.topAnchor, constant: -Self.barsSpacing)
        }
        aboveVoiceFollow?.isActive = true
    }

    func setBarsShown(_ shown: Bool) {
        aboveBars?.isActive = shown
    }

    // MARK: Private

    private var aboveBars: NSLayoutConstraint? {
        didSet { oldValue?.isActive = false }
    }

    private var aboveVoiceFollow: NSLayoutConstraint? {
        didSet { oldValue?.isActive = false }
    }
}
