//
//  QuranViewController.swift
//  Quran
//
//  Created by Mohamed Afifi on 4/28/16.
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

import Combine
import Crashing
import Localization
import NoorUI
#if QURAN_SYNC
import QuranAnnotations
#endif
import QuranContentFeature
import QuranKit
import QuranLocalization
import QuranText
import QuranTextKit
import SwiftUI
import Timing
import UIKit
import UIx
import VLogging

class QuranViewController: BaseViewController, QuranViewDelegate,
    QuranPresentable, PopoverPresenterDelegate, ForcedNavigationBarVisibilityController
{
    // MARK: Lifecycle

    init(interactor: QuranInteractor) {
        self.interactor = interactor
        super.init(nibName: nil, bundle: nil)
        interactor.presenter = self
        interactor.start()
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Internal

    let interactor: QuranInteractor

    var pagesView: UIView { quranView!.contentView! }

    var bottomBarsHeight: CGFloat { quranView?.bottomBarsHeight ?? 0 }

    // MARK: - View hierarchy

    var navigationBarHidden: Bool { true }

    override var prefersHomeIndicatorAutoHidden: Bool {
        prefersStatusBarHidden
    }

    override var prefersStatusBarHidden: Bool {
        // hide if it is compact size or status bar is shown
        statusBarHidden || traitCollection.containsTraits(in: UITraitCollection(verticalSizeClass: .compact))
    }

    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation {
        .fade
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        interactor.lockedOrientations ?? super.supportedInterfaceOrientations
    }

    /// In focus mode the first swipe from the top edge brings the bars back rather than the system's.
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        interactor.isFocusModeOn ? .top : []
    }

    override func loadView() {
        let quranView = QuranView()
        quranView.hidesOwnBars = interactor.isHostChromeOn
        view = quranView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Set initial background color while the pages are being loaded, no need to listen for updates.
        view.backgroundColor = ThemeService.shared.themeStyle.backgroundColor
        quranView?.navigationItem.largeTitleDisplayMode = .never
        quranView?.delegate = self

        if #unavailable(iOS 26.0) {
            quranView?.navigationItem.titleView = TwoLineNavigationTitleView(
                firstLineFont: .boldSystemFont(ofSize: 15),
                secondLineFont: .systemFont(ofSize: 15, weight: .light)
            )
        }

        let backImage: UIImage?
        backImage = UIImage(systemName: "chevron.backward")

        quranView?.navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: backImage,
            style: .plain,
            target: self,
            action: #selector(backTapped)
        )

        setQuranMode(interactor.quranMode)
        setupContentStatus()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let barActionCount = ReaderBarActions.count(for: view.bounds.size)
        if barActionCount != self.barActionCount {
            self.barActionCount = barActionCount
            if let barBookmarkButton {
                setRightBarItems(bookmark: barBookmarkButton, animated: false)
            }
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        interactor.hostTraitsChanged()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // a swipe back that was let go stays on the reader
        isLeavingForGood = false
        crashContext.setScreen("quran")
        UIApplication.shared.isIdleTimerDisabled = true
        navigationController?.setNavigationBarHidden(true, animated: animated)
        setOuterTabBarHiddenForIOS26(true, animated: animated)
        // A push, unlike a full-screen presentation, doesn't make UIKit check the new orientations.
        updateSupportedOrientations()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // as My Stream's Android does on every resume, back from search or another screen over the reader too
        interactor.voiceFollowReaderShown()
        interactor.readerAppearanceChanged(true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isLeavingForGood = isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true
        interactor.readerAppearanceChanged(false)
        interactor.stopAutoTurnQuietly()
        interactor.stopVoiceFollowQuietly()
        crashContext.clearActiveList(owner: "quran_translation")
        navigationController?.setNavigationBarHidden(false, animated: animated)
        setOuterTabBarHiddenForIOS26(false, animated: animated)
        releaseOrientationLockOnLeaving()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        if isLeavingForGood {
            interactor.readerLeftForGood()
        }
    }

    // MARK: - Content Status

    func setupContentStatus() {
        interactor.$contentStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.updateContentStatus($0) }
            .store(in: &cancellables)
    }

    func hideBars() {
        setBarsHidden(true)
    }

    func refreshBarScrollEdgeInteractions() {
        quranView?.refreshScrollEdgeInteractions()
    }

    func startHiddenBarsTimer() {
        // increate the timer duration to give existing users the time to see the new buttons
        barsTimer = Timer(interval: 5) { [weak self] in
            if self?.presentedViewController == nil {
                self?.setBarsHidden(true)
            }
        }
    }

    // MARK: - Quran View Delegate

    func onQuranViewTapped(_ quranView: QuranView, at point: CGPoint) {
        if interactor.autoTurnUsesPageTap() || interactor.voiceFollowUsesPageTap(at: point) || interactor.hostTapUsed(at: point) {
            return
        }
        // As on quran_android, page taps leave the bars alone in focus mode.
        if interactor.contentStatus == nil && quranView.contentView != nil && !interactor.isFocusModeOn {
            setBarsHidden(!statusBarHidden)
        }
    }

    func onQuranViewSwipedDownFromTop(_ quranView: QuranView) {
        // Auto turn and voice follow keep the page clear, as on My Stream's Android.
        if interactor.autoTurn?.isActive != true, !interactor.isVoiceFollowActive {
            setBarsHidden(false)
        }
    }

    // MARK: - Reader Modes

    func setQuranMode(_ mode: QuranMode) {
        let showsTranslation = mode == .translation
        quranModeNavigationButton.image = UIImage(systemName: showsTranslation ? NoorSystemImage.book.rawValue : NoorSystemImage.translation.rawValue)
        quranModeNavigationButton.accessibilityLabel = lAndroid(showsTranslation ? "menu_back_to_page" : "menu_translation")
        quranView?.setTranslationStripShown(showsTranslation)
    }

    func setFocusMode(_ isOn: Bool) {
        quranView?.revealsBarsOnSwipeDownFromTop = isOn
        setBarsHidden(isOn)
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        showMarkerPopup(lAndroid(isOn ? "focus_mode_on" : "focus_mode_off"))
    }

    func presentTranslationStrip(_ viewController: UIViewController) {
        addChild(viewController)
        quranView?.addTranslationStripView(viewController.view)
        viewController.didMove(toParent: self)
    }

    func presentReadingModeBar(_ viewController: UIViewController) {
        addChild(viewController)
        quranView?.addReadingModeBarView(viewController.view)
        viewController.didMove(toParent: self)
    }

    func presentAutoTurn(_ controller: AutoTurnController) {
        let views = AutoTurnOverlayBuilder.build(controller: controller)
        for child in [views.timeLine, views.pausedChip, views.pill] {
            addChild(child)
        }
        quranView?.addAutoTurnViews(timeLine: views.timeLine.view, pausedChip: views.pausedChip.view, pill: views.pill.view)
        for child in [views.timeLine, views.pausedChip, views.pill] {
            child.didMove(toParent: self)
        }
        controller.$state
            .sink { [weak self] state in
                self?.quranView?.setAutoTurnShown(state != .idle, paused: state == .paused)
            }
            .store(in: &cancellables)
    }

    func presentVoiceFollowOverlay(_ viewController: UIViewController) {
        addChild(viewController)
        quranView?.addVoiceFollowView(viewController.view)
        viewController.didMove(toParent: self)
    }

    func setAutoTurnChromeVisible(_ visible: Bool) {
        setBarsHidden(!visible)
    }

    func scrollPage(toFraction fraction: Double) {
        quranView?.scrollPage(toFraction: fraction)
    }

    // MARK: - View Controllable

    func shareText(_ lines: [String], in sourceView: UIView, at point: CGPoint, completion: @escaping () -> Void) {
        let activityViewController = UIActivityViewController(activityItems: lines, applicationActivities: nil)
        activityViewController.completionWithItemsHandler = { _, _, _, _ in
            completion()
        }
        if let sharePresentationController = activityViewController.popoverPresentationController {
            sharePresentationController.sourceView = sourceView
            sharePresentationController.sourceRect = CGRect(x: point.x, y: point.y, width: 1, height: 1)
        }
        present(activityViewController, animated: true, completion: nil)
    }

    func presentWordPointer(_ viewController: UIViewController) {
        addChild(viewController)
        quranView?.addWordPointerView(viewController.view)
        viewController.didMove(toParent: self)
    }

    func dismissWordPointer(_ viewController: UIViewController) {
        removeChild(viewController)
    }

    /// A host that drew the More button gives where it is, and the menu opens there, kept inside the view.
    func presentMoreMenu(_ viewController: UIViewController, at anchor: CGRect?) {
        guard let anchor else {
            presentPopover(viewController, pointingTo: moreNavigationButton)
            return
        }
        let rect = QuranView.popoverRect(for: view.convert(anchor, from: nil), in: view.bounds)
        popoverPresenter.present(
            presenting: self,
            presented: viewController,
            pointingTo: view,
            at: rect,
            permittedArrowDirections: []
        )
    }

    func presentTranslationsSelection(_ viewController: UIViewController) {
        let translationsNavigationController = TranslationsSelectionNavigationController(rootViewController: viewController)
        viewController.navigationItem.leftBarButtonItem = NavigationBarButton.close { [weak self] in
            self?.onTranslationsSelectionDoneTapped()
        }
        present(translationsNavigationController, animated: true, completion: nil)
    }

    func presentSearch(_ viewController: UIViewController) {
        let focus = {
            // The bar only takes focus once its controller is active, a turn of the run loop later.
            let controller = viewController.navigationItem.searchController
            controller?.isActive = true
            DispatchQueue.main.async { controller?.searchBar.becomeFirstResponder() }
        }
        if let navigationController {
            navigationController.pushViewController(viewController, animated: true)
            if let coordinator = navigationController.transitionCoordinator {
                coordinator.animate(alongsideTransition: nil) { _ in focus() }
            } else {
                focus()
            }
        } else {
            let navigationController = BaseNavigationController(rootViewController: viewController)
            viewController.navigationItem.leftBarButtonItem = NavigationBarButton.close { [weak self] in
                self?.dismiss(animated: true)
            }
            present(navigationController, animated: true, completion: focus)
        }
    }

    func dismissSearch(completion: @escaping () -> Void) {
        if let navigationController, navigationController.viewControllers.contains(self), navigationController.topViewController !== self {
            // The search controller, deactivating as it leaves, shows the bar again after viewWillAppear hid it.
            let returned = { [weak navigationController] in
                navigationController?.setNavigationBarHidden(true, animated: false)
                completion()
            }
            navigationController.popToViewController(self, animated: true)
            if let coordinator = navigationController.transitionCoordinator {
                coordinator.animate(alongsideTransition: nil) { _ in returned() }
            } else {
                returned()
            }
        } else {
            dismiss(animated: true, completion: completion)
        }
    }

    func presentAudioManager(_ viewController: UIViewController) {
        let navigationController = BaseNavigationController(rootViewController: viewController)
        viewController.navigationItem.leftBarButtonItem = NavigationBarButton.close { [weak self] in
            self?.dismiss(animated: true)
        }
        present(navigationController, animated: true)
    }

    func presentGoTo(_ viewController: UIViewController) {
        present(viewController, animated: true)
    }

    func presentAudioBanner(_ audioBanner: UIViewController) {
        addChild(audioBanner)
        quranView?.addAudioBannerView(audioBanner.view)
        audioBanner.didMove(toParent: self)
        quranView?.setAudioBarHidden(false)
    }

    func presentAyahMenu(_ viewController: UIViewController, in sourceView: UIView, at point: CGPoint) {
        ayahMenuViewController = viewController
        popoverPresenter.present(
            presenting: self,
            presented: viewController,
            pointingTo: sourceView,
            at: CGRect(x: point.x, y: point.y, width: 1, height: 1),
            permittedArrowDirections: []
        )
    }

    #if QURAN_SYNC
    func presentReadingBookmarkMenu(_ viewController: UIViewController) {
        presentPopover(viewController, pointingTo: readingBookmarkMenuNavigationButton)
    }

    func presentReadingBookmarkMenu(_ viewController: UIViewController, in sourceView: UIView, at rect: CGRect) {
        popoverPresenter.present(
            presenting: self,
            presented: viewController,
            pointingTo: sourceView,
            at: rect,
            permittedArrowDirections: []
        )
    }

    func presentBookmarkAyahs(_ viewController: UIViewController) {
        presentPageSheet(viewController)
    }

    func presentAyahNotes(_ viewController: UIViewController) {
        presentPageSheet(viewController)
    }

    private func presentPageSheet(_ viewController: UIViewController) {
        if let sheet = viewController.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(viewController, animated: true)
    }
    #endif

    func presentQuranContent(_ viewController: ContentViewController) {
        addContent(viewController)
    }

    func presentTranslatedVerse(_ viewController: UIViewController, didDismiss: @escaping () -> Void) {
        if let sheet = viewController.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        if let navigationController = viewController as? UINavigationController {
            navigationController.visibleViewController?.navigationItem.leftBarButtonItem = NavigationBarButton.close { [weak self] in
                self?.dismiss(animated: true)
            }
        }
        presentationsMonitor.monitor(viewController, actions: .init(didDismiss: { _ in
            didDismiss()
        }))
        present(viewController, animated: true)
    }

    override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil) {
        super.present(viewControllerToPresent, animated: flag, completion: completion)
        watchPresentationForHost()
    }

    /// A host drawing the bars is told when something is over the reader and when it is gone; UIKit says nothing of a
    /// popover or sheet the user closes by a click outside.
    private func watchPresentationForHost() {
        guard interactor.isHostChromeOn else { return }
        interactor.hostTraitsChanged()
        presentationWatch?.invalidate()
        presentationWatch = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                self.interactor.hostTraitsChanged()
                if self.presentedViewController == nil { timer.invalidate() }
            }
        }
    }

    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        if let presentedViewController {
            presentationsMonitor.dismiss(presentedViewController)
        }
        super.dismiss(animated: flag, completion: completion)
    }

    override func presentationWasDropped(_ viewController: UIViewController) {
        // Undo what the presentation set up: a monitored sheet's dismissal handler clears its
        // highlight, and the ayah menu's highlight is cleared like a dismissed popover's.
        presentationsMonitor.dismiss(viewController)
        if viewController === ayahMenuViewController {
            interactor.didDismissPopover()
        }
    }

    func dismissPresentedViewController(completion: (() -> Void)?) {
        // The user may have already dismissed it, e.g. by tapping outside a popover.
        guard let presentedViewController else {
            completion?()
            return
        }
        // Dismissing mid-transition may be ignored, and presenting would be dropped, so retry once
        // the transition ends. UIKit may still report it inside the completion, so wait a turn.
        if presentedViewController.isBeingDismissed || presentedViewController.isBeingPresented {
            let coordinator = presentedViewController.transitionCoordinator ?? transitionCoordinator
            let queued = coordinator?.animate(alongsideTransition: nil) { [weak self] _ in
                DispatchQueue.main.async { self?.dismissPresentedViewController(completion: completion) }
            } ?? false
            if !queued {
                completion?()
            }
            return
        }
        dismiss(animated: true, completion: completion)
    }

    func didDismissPopover() {
        interactor.didDismissPopover()
    }

    func showMarkerPopup(_ text: String) {
        markerPopupView?.removeFromSuperview()
        let popup = QuranMarkerPopupView(text: text)
        markerPopupView = popup
        let bottomInset = max(bottomBarsHeight, view.safeAreaInsets.bottom)
        popup.show(in: view, bottomOffset: bottomInset + Self.markerPopupSpacing)
    }

    func updateSupportedOrientations() {
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
        } else {
            if let orientations = interactor.lockedOrientations {
                let orientation: UIInterfaceOrientation = orientations == .landscape ? .landscapeRight : .portrait
                UIDevice.current.setValue(orientation.rawValue, forKey: "orientation")
            }
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }

    func setVisiblePages(_ pages: [Page]) {
        title = pages.map { $0.startSura.localizedName(withPrefix: true) }.joined(separator: l("list.separator.comma"))
        updateTitle(pages)
    }

    #if QURAN_SYNC
    func updateReadingBookmark(_ bookmark: PlacedReadingBookmark?) {
        let style: ReadingBookmarkIcon.Style = bookmark == nil ? .outline : .filled
        readingBookmarkMenuNavigationButton.image = ReadingBookmarkIcon.image(
            style: style,
            badge: .ellipsis
        )
        readingBookmarkMenuNavigationButton.tintColor = bookmark?.slot.color
        readingBookmarkMenuNavigationButton.accessibilityValue = bookmark?.displayName
        setRightBarItems(bookmark: readingBookmarkMenuNavigationButton, animated: false)
    }
    #else
    func updateBookmark(_ isBookmarked: Bool) {
        updateRightBarItems(animated: false, isBookmarked: isBookmarked)
    }
    #endif

    // MARK: Private

    private class TranslationsSelectionNavigationController: BaseNavigationController {}

    private var contentStatusView: UIHostingController<ContentStatusView>?

    private var cancellables: Set<AnyCancellable> = []
    private lazy var popoverPresenter = PhonePopoverPresenter(delegate: self)
    private let presentationsMonitor = PresentationsMonitor()
    private var presentationWatch: Foundation.Timer?
    private weak var ayahMenuViewController: UIViewController?

    // MARK: - Navigation bars

    private static let markerPopupSpacing: CGFloat = 56

    private var barsTimer: Timing.Timer?
    private weak var markerPopupView: QuranMarkerPopupView?
    private var barBookmarkButton: UIBarButtonItem?
    /// Closing, or replaced in its navigation stack, rather than covered by a pushed screen.
    private var isLeavingForGood = false
    private var barActionCount = 0

    // MARK: - Navigation Bar

    private lazy var settingsNavigationButton = NavigationBarButton.secondary(
        systemName: NoorSystemImage.settings.rawValue,
        accessibilityLabel: lAndroid("menu_settings")
    ) { [weak self] in
        self?.interactor.onThemeSettingsTapped()
    }

    private lazy var searchNavigationButton = NavigationBarButton.secondary(
        systemName: NoorSystemImage.search.rawValue,
        accessibilityLabel: lAndroid("menu_search")
    ) { [weak self] in
        self?.interactor.onSearchTapped()
    }

    /// quran_android's Show Translation, which reads Show Quran in translation mode.
    private lazy var quranModeNavigationButton = NavigationBarButton.secondary(
        systemName: NoorSystemImage.translation.rawValue,
        accessibilityLabel: lAndroid("menu_translation")
    ) { [weak self] in
        self?.interactor.toggleQuranMode()
    }

    private lazy var moreNavigationButton: UIBarButtonItem = {
        let button = UIBarButtonItem(
            image: NavigationBarButton.overflowImage,
            style: .plain,
            target: self,
            action: #selector(onMoreBarButtonTapped(_:))
        )
        button.accessibilityLabel = l("button.more")
        return button
    }()

    #if QURAN_SYNC
    private lazy var readingBookmarkMenuNavigationButton: UIBarButtonItem = {
        let button = UIBarButtonItem(
            image: ReadingBookmarkIcon.image(style: .outline, badge: .ellipsis),
            style: .plain,
            target: self,
            action: #selector(onReadingBookmarkMenuButtonTapped)
        )
        button.accessibilityLabel = l("bookmarks.reading.choose.accessibility-label")
        return button
    }()
    #endif

    private var titleView: TwoLineNavigationTitleView? { quranView?.navigationItem.titleView as? TwoLineNavigationTitleView }
    private var quranView: QuranView? {
        view as? QuranView
    }

    private var statusBarHidden = false {
        didSet {
            setNeedsStatusBarAppearanceUpdate()
            setNeedsUpdateOfHomeIndicatorAutoHidden()
        }
    }

    private func stopBarHiddenTimer() {
        barsTimer?.cancel()
        barsTimer = nil
    }

    /// The screen the reader leaves for may not allow the orientation the lock kept.
    private func releaseOrientationLockOnLeaving() {
        guard interactor.lockedOrientations != nil, let navigationController else {
            return
        }
        let update = { [weak navigationController] in
            if #available(iOS 16.0, *) {
                navigationController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            } else {
                UIViewController.attemptRotationToDeviceOrientation()
            }
        }
        if let transitionCoordinator {
            transitionCoordinator.animate(alongsideTransition: nil) { _ in update() }
        } else {
            update()
        }
    }

    private func setOuterTabBarHiddenForIOS26(_ hidden: Bool, animated: Bool) {
        // On iPadOS 26, UIKit can leave the top tab bar visible despite hidesBottomBarWhenPushed.
        // Explicitly hiding the active tab bar works around that UIKit regression.
        guard #available(iOS 26.0, *) else { return }
        tabBarController?.setTabBarHidden(hidden, animated: animated)
    }

    @objc
    private func backTapped() {
        interactor.onBackTapped()
    }

    private func updateContentStatus(_ newStatus: ContentStatusView.State?) {
        if let newStatus {
            if let contentStatusView {
                contentStatusView.rootView = ContentStatusView(state: newStatus)
            } else {
                let contentStatusView = UIHostingController(rootView: ContentStatusView(state: newStatus))
                self.contentStatusView = contentStatusView
                addContent(contentStatusView)
            }
        } else {
            if let contentStatusView {
                removeChild(contentStatusView)
            }
        }
    }

    private func setBarsHidden(_ hidden: Bool) {
        // remove the timer
        stopBarHiddenTimer()

        quranView?.setBarsHidden(hidden, animated: true)
        interactor.barsVisibilityChanged(!hidden)

        NoorAnimation.animate {
            self.statusBarHidden = hidden
        }
    }

    private func addContent(_ viewController: UIViewController) {
        addChild(viewController)
        quranView?.addContentView(viewController.view)
        viewController.didMove(toParent: self)
    }

    private func onTranslationsSelectionDoneTapped() {
        logger.info("Quran: translations selection dismissed")
        // UIKit ignores dismiss once a presentation is stuck mid-dismissal; record it in case
        // BaseViewController's present guard misses a path.
        if let presentedViewController, presentedViewController.isBeingDismissed,
           presentedViewController.transitionCoordinator == nil
        {
            crasher.recordError(PresentationError.stuckDismissal, reason: "Translations sheet dismissal is stuck")
        }
        dismiss(animated: true)
    }

    private func updateTitle(_ pages: [Page]) {
        if pages.isEmpty {
            if #available(iOS 26.0, *) {
                quranView?.navigationItem.attributedTitle = nil
                quranView?.navigationItem.subtitle = nil
            } else {
                titleView?.firstLine = ""
                titleView?.secondLine = ""
                titleView?.isAccessibilityElement = false
            }
            return
        }
        let suras = pages.map(\.startSura)
        let pageDescription = pages.localizedDescription(printName: interactor.printName)
        let sura = suras.min()!
        let suraReference: MultipartText = "\(sura: sura)"
        if #available(iOS 26.0, *) {
            quranView?.navigationItem.attributedTitle = AttributedString(
                suraReference.attributedString(ofSize: .subheadline)
            )
            quranView?.navigationItem.subtitle = pageDescription
        } else {
            titleView?.firstLineAttributedText = suraReference.attributedString(ofSize: .subheadline)
            titleView?.secondLine = pageDescription
            titleView?.isAccessibilityElement = true
            titleView?.accessibilityLabel = [suraReference.accessibilityText, pageDescription].joined(separator: l("list.separator"))
        }
    }

    /// quran_android's actions in its order, as many as fit, then its overflow. Those left off stay in More.
    private func setRightBarItems(bookmark: UIBarButtonItem, animated: Bool) {
        barBookmarkButton = bookmark
        var actions = [bookmark, quranModeNavigationButton]
        if interactor.canSearch {
            actions.append(searchNavigationButton)
        }
        actions.append(settingsNavigationButton)
        barActionCount = ReaderBarActions.count(for: view.bounds.size)
        let shownActions = actions.prefix(barActionCount)
        quranView?.navigationItem.setRightBarButtonItems([moreNavigationButton] + shownActions.reversed(), animated: animated)
    }

    #if !QURAN_SYNC
    private func updateRightBarItems(animated: Bool, isBookmarked: Bool) {
        let bookmarkImage = UIImage.symbol(isBookmarked ? "bookmark.fill" : "bookmark")
        let bookmark = UIBarButtonItem(image: bookmarkImage, style: .plain, target: self, action: #selector(onBookmarkButtonTapped))
        bookmark.accessibilityLabel = l(isBookmarked ? "bookmarks.page.remove" : "bookmarks.page.add")
        if isBookmarked {
            bookmark.tintColor = .systemRed
        }

        setRightBarItems(bookmark: bookmark, animated: animated)
    }
    #endif

    #if !QURAN_SYNC
    @objc
    private func onBookmarkButtonTapped() {
        Task {
            await interactor.toogleBookmark()
        }
    }
    #endif

    #if QURAN_SYNC
    @objc
    private func onReadingBookmarkMenuButtonTapped() {
        interactor.onReadingBookmarkMenuTapped()
    }
    #endif

    @objc
    private func onMoreBarButtonTapped(_ barButton: UIBarButtonItem) {
        interactor.onMoreBarButtonTapped()
    }
}

private enum PresentationError: Error {
    case stuckDismissal
}
