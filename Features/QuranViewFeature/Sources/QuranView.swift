//
//  QuranView.swift
//  Quran
//
//  Created by Mohamed Afifi on 5/12/16.
//
//  Quran for iOS is a Quran reading application for iOS.
//  Copyright (C) 2017  Quran.com
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
import NoorUI
import UIKit
import UIx
import ViewConstrainer

@MainActor
protocol QuranViewDelegate: AnyObject {
    /// `point`: where, in the window.
    func onQuranViewTapped(_ quranView: QuranView, at point: CGPoint)
    func onQuranViewSwipedDownFromTop(_ quranView: QuranView)
}

class QuranView: UIView, UIGestureRecognizerDelegate, UINavigationBarDelegate {
    // MARK: Lifecycle

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("Not implemented")
    }

    init() {
        super.init(frame: .zero)
        setUp()
    }

    // MARK: Internal

    weak var delegate: QuranViewDelegate?

    var contentView: UIView?

    /// A host that draws the reader's bars itself, as My Stream's Mac window does, leaves the navigation bar hidden.
    var hidesOwnBars = false {
        didSet { if hidesOwnBars { setBarsHidden(audioBarHidden) } }
    }

    let navigationBar = UINavigationBar()
    let navigationItem = UINavigationItem()

    /// quran_android's focus mode brings the hidden bars back with a swipe from the top edge.
    var revealsBarsOnSwipeDownFromTop = false

    /// How far the audio bar, with the reading modes above it, reaches above the window's bottom edge, or 0
    /// while it's hidden.
    var bottomBarsHeight: CGFloat {
        guard let audioView, !audioBarHidden, let window else {
            return 0
        }
        let topBar = readingModeBarView ?? audioView
        let barsTop = topBar.convert(topBar.bounds, to: window).minY
        return max(0, window.bounds.height - barsTop)
    }

    override func layoutSubviews() {
        navigationItem.titleView?.setNeedsLayout()
        super.layoutSubviews()
        configureNavigationBarScrollEdgeEffectIfNeeded()
        configureAudioBarScrollEdgeEffectIfNeeded()
    }

    func addWordPointerView(_ wordPointerView: UIView) {
        addAutoLayoutSubview(wordPointerView)
        wordPointerView.vc.edges()
    }

    func addContentView(_ contentView: UIView) {
        self.contentView = contentView
        addAutoLayoutSubview(contentView)
        contentView.vc
            .verticalEdges()
            .horizontalEdges()
        sendSubviewToBack(contentView)
    }

    func addAudioBannerView(_ audioBannerView: UIView) {
        audioView = audioBannerView
        addAutoLayoutSubview(audioBannerView)
        audioBannerView.vc
            .horizontalEdges()
            .bottom()
        updateAudioBarVisibility()
        pinReadingModeBar()
        pinMemoriseBar()
    }

    /// My Stream's Android gives the reading modes a bar of their own across the screen, just above the audio
    /// bar, and moves it with the bars.
    func addReadingModeBarView(_ barView: UIView) {
        readingModeBarView = barView
        barView.accessibilityIdentifier = "reader.readingModeBar"
        addAutoLayoutSubview(barView)
        barView.vc.horizontalEdges()
        pinReadingModeBar()
        updateReadingModeBarVisibility()
        pinMemoriseBar()
    }

    /// My Stream's Memorise lays its step bar over the page, above the reading modes and voice follow's pill.
    func setMemoriseBarView(_ barView: UIView?, atTop: Bool = false) {
        memoriseBarSlot.setView(barView, in: self, atTop: atTop)
        pinMemoriseBar()
    }

    var memoriseBarView: UIView? {
        memoriseBarSlot.view
    }

    // MARK: - Auto Page Turn

    /// The time line runs along the top of the page, the pill sits at the foot with the Paused chip above it.
    func addAutoTurnViews(timeLine: UIView, pausedChip: UIView, pill: UIView) {
        for view in [timeLine, pausedChip, pill] {
            addAutoLayoutSubview(view)
            view.isHidden = true
        }
        autoTurnPillView = pill
        autoTurnTimeLineView = timeLine
        autoTurnPausedChipView = pausedChip
        timeLine.vc.horizontalEdges()
        NSLayoutConstraint.activate([
            timeLine.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            pill.centerXAnchor.constraint(equalTo: centerXAnchor),
            pill.leadingAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor),
            pill.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -Self.autoTurnPillSpacing),
            pausedChip.centerXAnchor.constraint(equalTo: centerXAnchor),
            pausedChip.bottomAnchor.constraint(equalTo: pill.topAnchor, constant: -Self.autoTurnPillSpacing),
        ])
    }

    /// My Stream's voice follow lays its pill at the page's foot, where auto turn's sits; the two never run together.
    func addVoiceFollowView(_ view: UIView) {
        voiceFollowView = view
        addAutoLayoutSubview(view)
        NSLayoutConstraint.activate([
            view.centerXAnchor.constraint(equalTo: centerXAnchor),
            view.leadingAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor),
            view.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -Self.autoTurnPillSpacing),
        ])
        pinMemoriseBar()
    }

    func setAutoTurnShown(_ shown: Bool, paused: Bool) {
        autoTurnTimeLineView?.isHidden = !shown
        autoTurnPillView?.isHidden = !shown
        autoTurnPausedChipView?.isHidden = !(shown && paused)
    }

    /// Glides a page taller than the screen, as in landscape, from its top (0) to its bottom (1).
    func scrollPage(toFraction fraction: Double) {
        guard let scrollView = contentScrollView() else {
            return
        }
        let inset = scrollView.adjustedContentInset
        let top = -inset.top
        let bottom = scrollView.contentSize.height - scrollView.bounds.height + inset.bottom
        guard bottom - top > 1 else {
            return
        }
        let y = top + (bottom - top) * CGFloat(min(1, max(0, fraction)))
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y), animated: false)
    }

    func setBarsHidden(_ hidden: Bool, animated: Bool = false, completion: (() -> Void)? = nil) {
        let navigationBarStateChanged = navigationBarHidden != (hidden || hidesOwnBars)
        let audioBarStateChanged = audioBarHidden != hidden
        navigationBarHidden = hidden || hidesOwnBars
        audioBarHidden = hidden
        configureNavigationBarScrollEdgeEffectIfNeeded()
        configureAudioBarScrollEdgeEffectIfNeeded()
        memoriseBarSlot.setBarsShown(!hidden)

        barsVisibilityAnimationID &+= 1
        let animationID = barsVisibilityAnimationID
        let animateNavigationBar = prepareBarForVisibilityTransition(
            navigationBar,
            hidden: navigationBarHidden,
            animated: animated,
            stateChanged: navigationBarStateChanged
        )
        let animateAudioBar = prepareBarForVisibilityTransition(
            audioView,
            hidden: hidden,
            animated: animated,
            stateChanged: audioBarStateChanged
        )
        let animateTranslationStrip = prepareBarForVisibilityTransition(
            translationStripView,
            hidden: translationStripHidden,
            animated: animated,
            stateChanged: translationStripShown && (hidesOwnBars ? audioBarStateChanged : navigationBarStateChanged)
        )
        let animateReadingModeBar = prepareBarForVisibilityTransition(
            readingModeBarView,
            hidden: hidden,
            animated: animated,
            stateChanged: audioBarStateChanged
        )
        guard animateNavigationBar || animateAudioBar || animateTranslationStrip || animateReadingModeBar else {
            completion?()
            return
        }

        NoorAnimation.animate {
            if animateNavigationBar {
                self.navigationBar.alpha = hidden ? 0 : 1
            }
            if animateAudioBar {
                self.audioView?.alpha = hidden ? 0 : 1
            }
            if animateTranslationStrip {
                self.translationStripView?.alpha = hidden ? 0 : 1
            }
            if animateReadingModeBar {
                self.readingModeBarView?.alpha = hidden ? 0 : 1
            }
            if self.memoriseBarView != nil {
                self.layoutIfNeeded()
            }
        } completion: { [weak self] in
            guard let self, barsVisibilityAnimationID == animationID else { return }
            if animateNavigationBar, navigationBarHidden == hidden {
                updateNavigationBarVisibility()
            }
            if animateAudioBar, audioBarHidden == hidden {
                updateAudioBarVisibility()
            }
            if animateTranslationStrip {
                updateTranslationStripVisibility()
            }
            if animateReadingModeBar, audioBarHidden == hidden {
                updateReadingModeBarVisibility()
            }
            completion?()
        }
    }

    // MARK: - Translation Strip

    func addTranslationStripView(_ stripView: UIView) {
        translationStripView = stripView
        addAutoLayoutSubview(stripView)
        stripView.vc.horizontalEdges()
        stripView.topAnchor.constraint(equalTo: hidesOwnBars ? safeAreaLayoutGuide.topAnchor : navigationBar.bottomAnchor).isActive = true
        updateTranslationStripVisibility()
    }

    /// quran_android shows the strip in translation mode, while the bars show.
    func setTranslationStripShown(_ shown: Bool) {
        translationStripShown = shown
        translationStripView?.layer.removeAllAnimations()
        updateTranslationStripVisibility()
    }

    func setAudioBarHidden(_ hidden: Bool) {
        audioBarHidden = hidden
        memoriseBarSlot.setBarsShown(!hidden)
        configureAudioBarScrollEdgeEffectIfNeeded()
        audioView?.layer.removeAllAnimations()
        updateAudioBarVisibility()
        readingModeBarView?.layer.removeAllAnimations()
        updateReadingModeBarVisibility()
    }

    func refreshScrollEdgeInteractions() {
        configureNavigationBarScrollEdgeEffectIfNeeded()
        configureAudioBarScrollEdgeEffectIfNeeded()
    }

    @objc
    func onViewTapped(_ sender: UITapGestureRecognizer) {
        let bars = [audioView, translationStripView, readingModeBarView, autoTurnPillView, voiceFollowView, memoriseBarView]
        for bar in bars.compactMap({ $0 }) where bar.isUserInteractionEnabled && !bar.isHidden {
            if bar.bounds.contains(sender.location(in: bar)) {
                return
            }
        }
        delegate?.onQuranViewTapped(self, at: sender.location(in: nil))
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === swipeDownFromTopGesture {
            let location = swipeDownFromTopGesture.location(in: self)
            let translation = swipeDownFromTopGesture.translation(in: self)
            let start = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
            return revealsBarsOnSwipeDownFromTop
                && isSwipeDownFromTop(start: start, velocity: swipeDownFromTopGesture.velocity(in: self))
        }
        return gestureRecognizer != tapGesture || !isFirstResponder // dismiss bars only if not first responder
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        // Leaves page turns and scrolling to the content.
        gestureRecognizer === swipeDownFromTopGesture
    }

    func isSwipeDownFromTop(start: CGPoint, velocity: CGPoint) -> Bool {
        start.y <= safeAreaInsets.top + topEdgeSwipeHeight && velocity.y > abs(velocity.x)
    }

    // MARK: Private

    private let tapGesture = UITapGestureRecognizer()
    private let swipeDownFromTopGesture = UIPanGestureRecognizer()
    private let topEdgeSwipeHeight: CGFloat = 32
    private static let readingModeBarSpacing: CGFloat = 8
    private static let autoTurnPillSpacing: CGFloat = 16

    private var audioView: UIView?
    private var translationStripView: UIView?
    private var readingModeBarView: UIView?
    private var readingModeBarBottom: NSLayoutConstraint?
    private var autoTurnPillView: UIView?
    private var autoTurnTimeLineView: UIView?
    private var autoTurnPausedChipView: UIView?
    private var voiceFollowView: UIView?
    private let memoriseBarSlot = MemoriseBarSlot()
    private var translationStripShown = false
    private var navigationBarHidden = false
    private var audioBarHidden = false
    // Prevent an interrupted animation from finalizing a newer visibility request.
    private var barsVisibilityAnimationID = 0
    private var navigationBarScrollEdgeInteraction: (any UIInteraction)?
    private var audioBarScrollEdgeInteraction: (any UIInteraction)?

    private func configureNavigationBarScrollEdgeEffectIfNeeded() {
        guard #available(iOS 26.0, *) else { return }

        guard !navigationBarHidden,
              let scrollView = contentScrollView()
        else {
            if let interaction = navigationBarScrollEdgeInteraction {
                navigationBar.removeInteraction(interaction)
                navigationBarScrollEdgeInteraction = nil
            }
            return
        }

        let interaction: UIScrollEdgeElementContainerInteraction
        if let existingInteraction = navigationBarScrollEdgeInteraction as? UIScrollEdgeElementContainerInteraction {
            interaction = existingInteraction
        } else {
            interaction = UIScrollEdgeElementContainerInteraction()
            interaction.edge = .top
            navigationBarScrollEdgeInteraction = interaction
            navigationBar.addInteraction(interaction)
        }
        interaction.scrollView = scrollView
    }

    private func configureAudioBarScrollEdgeEffectIfNeeded() {
        guard #available(iOS 26.0, *) else { return }
        guard let audioView else { return }

        guard !audioBarHidden,
              let scrollView = contentScrollView()
        else {
            if let interaction = audioBarScrollEdgeInteraction {
                audioView.removeInteraction(interaction)
                audioBarScrollEdgeInteraction = nil
            }
            return
        }

        let interaction: UIScrollEdgeElementContainerInteraction
        if let existingInteraction = audioBarScrollEdgeInteraction as? UIScrollEdgeElementContainerInteraction {
            interaction = existingInteraction
        } else {
            interaction = UIScrollEdgeElementContainerInteraction()
            interaction.edge = .bottom
            audioBarScrollEdgeInteraction = interaction
            audioView.addInteraction(interaction)
        }
        interaction.scrollView = scrollView
    }

    private func contentScrollView() -> UIScrollView? {
        guard let contentViewController = contentView?.nearestViewController,
              let pageViewController = contentViewController.findViewController(ofType: UIPageViewController.self),
              let pageView = pageViewController.mostVisibleViewController?.viewIfLoaded
        else {
            return nil
        }

        return pageView.mostVisibleSubview(ofType: UIScrollView.self)
    }

    private func updateNavigationBarVisibility() {
        updateBarVisibility(navigationBar, hidden: navigationBarHidden)
    }

    private func updateAudioBarVisibility() {
        updateBarVisibility(audioView, hidden: audioBarHidden)
    }

    private func updateReadingModeBarVisibility() {
        updateBarVisibility(readingModeBarView, hidden: audioBarHidden)
    }

    private func pinReadingModeBar() {
        guard let readingModeBarView else {
            return
        }
        readingModeBarBottom?.isActive = false
        let barsTop = audioView?.topAnchor ?? safeAreaLayoutGuide.bottomAnchor
        readingModeBarBottom = readingModeBarView.bottomAnchor.constraint(equalTo: barsTop, constant: -Self.readingModeBarSpacing)
        readingModeBarBottom?.isActive = true
    }

    private func pinMemoriseBar() {
        memoriseBarSlot.pin(
            barsTop: readingModeBarView ?? audioView,
            barsShown: !audioBarHidden,
            voiceFollow: voiceFollowView,
            navigationBar: hidesOwnBars ? nil : navigationBar
        )
    }

    private var translationStripHidden: Bool {
        !translationStripShown || (hidesOwnBars ? audioBarHidden : navigationBarHidden)
    }

    private func updateTranslationStripVisibility() {
        updateBarVisibility(translationStripView, hidden: translationStripHidden)
    }

    @objc
    private func onSwipeDownFromTop(_ sender: UIPanGestureRecognizer) {
        if sender.state == .began {
            delegate?.onQuranViewSwipedDownFromTop(self)
        }
    }

    private func prepareBarForVisibilityTransition(
        _ view: UIView?,
        hidden: Bool,
        animated: Bool,
        stateChanged: Bool
    ) -> Bool {
        guard let view else { return false }
        guard animated, stateChanged else {
            view.layer.removeAllAnimations()
            updateBarVisibility(view, hidden: hidden)
            return false
        }

        if !hidden, view.isHidden {
            view.alpha = 0
        }
        view.isHidden = false
        view.isUserInteractionEnabled = !hidden
        return true
    }

    private func updateBarVisibility(_ view: UIView?, hidden: Bool) {
        view?.isHidden = hidden
        view?.isUserInteractionEnabled = !hidden
        view?.alpha = 1
    }

    private func setUp() {
        clipsToBounds = true
        tapGesture.addTarget(self, action: #selector(onViewTapped(_:)))
        tapGesture.delegate = self
        addGestureRecognizer(tapGesture)

        swipeDownFromTopGesture.addTarget(self, action: #selector(onSwipeDownFromTop(_:)))
        swipeDownFromTopGesture.delegate = self
        swipeDownFromTopGesture.cancelsTouchesInView = false
        addGestureRecognizer(swipeDownFromTopGesture)

        // navigation bar
        addAutoLayoutSubview(navigationBar)
        navigationBar.vc.horizontalEdges()
        safeAreaLayoutGuide.topAnchor.constraint(equalTo: navigationBar.topAnchor).isActive = true
        navigationBar.pushItem(navigationItem, animated: false)
        navigationBar.delegate = self
    }
}
