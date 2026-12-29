//
//  MemoriseBarSlot.swift
//  QuranEngine
//

import UIKit
import UIx

/// Where My Stream's Memorise lays its step bar, as Android's HifzBar: just above the reader's controls while they
/// show and above voice follow's pill and hint, else near the foot of the page. The lesson's card (Learn with the
/// teacher) uses it too, and can sit at the top, below the navigation bar while that shows.
@MainActor
final class MemoriseBarSlot {
    // MARK: Internal

    static let barsSpacing: CGFloat = 8
    static let bottomSpacing: CGFloat = 24
    static let topSpacing: CGFloat = 8

    private(set) var view: UIView?

    /// Puts `view` in `container` in place of the one before; nil leaves the slot empty.
    func setView(_ view: UIView?, in container: UIView, atTop: Bool = false) {
        self.view?.removeFromSuperview()
        aboveBars = nil
        aboveVoiceFollow = nil
        belowNavigationBar = nil
        self.atTop = atTop
        self.view = view
        guard let view else {
            return
        }
        container.addAutoLayoutSubview(view)
        let safeArea = container.safeAreaLayoutGuide
        let readable = container.readableContentGuide
        if atTop {
            let highest = view.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: Self.topSpacing)
            highest.priority = .defaultHigh
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: readable.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: readable.trailingAnchor),
                view.topAnchor.constraint(greaterThanOrEqualTo: safeArea.topAnchor, constant: Self.topSpacing),
                highest,
            ])
            return
        }
        let lowest = view.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor, constant: -Self.bottomSpacing)
        // Weaker than what holds a view at its own height, or it squeezes the pill flat instead of standing above it.
        lowest.priority = .defaultLow + 1
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: readable.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: readable.trailingAnchor),
            view.bottomAnchor.constraint(lessThanOrEqualTo: safeArea.bottomAnchor, constant: -Self.bottomSpacing),
            lowest,
        ])
    }

    /// Keeps the bar above `barsTop` while `barsShown`, and above `voiceFollow`, whose empty overlay has no height.
    func pin(barsTop: UIView?, barsShown: Bool, voiceFollow: UIView?, navigationBar: UIView? = nil) {
        guard let view else {
            return
        }
        if atTop {
            belowNavigationBar = navigationBar.map {
                view.topAnchor.constraint(greaterThanOrEqualTo: $0.bottomAnchor, constant: Self.topSpacing)
            }
            belowNavigationBar?.isActive = barsShown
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
        belowNavigationBar?.isActive = shown
    }

    // MARK: Private

    private var atTop = false

    private var belowNavigationBar: NSLayoutConstraint? {
        didSet { oldValue?.isActive = false }
    }

    private var aboveBars: NSLayoutConstraint? {
        didSet { oldValue?.isActive = false }
    }

    private var aboveVoiceFollow: NSLayoutConstraint? {
        didSet { oldValue?.isActive = false }
    }
}
