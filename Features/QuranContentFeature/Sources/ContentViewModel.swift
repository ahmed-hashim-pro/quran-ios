//
//  ContentViewModel.swift
//  Quran
//
//  Created by Afifi, Mohamed on 9/1/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import Analytics
import AnnotationsService
import Combine
import CombineSchedulers
import Crashing
import QuranAnnotations
import QuranImageFeature
import QuranKit
import QuranPagesFeature
import QuranText
import QuranTextKit
import QuranTranslationFeature
import TranslationService
import UIKit
import Utilities
import VLogging

@MainActor
public protocol ContentListener: AnyObject {
    func userWillBeginDragScroll()
    func contentViewDidChangeVisiblePage()
    func presentAyahMenu(in sourceView: UIView, at point: CGPoint, verses: [AyahNumber])
    /// A press and hold began on `word` (`began`), or ended; true when the host took it instead of the ayah menu.
    func pressUsed(on word: Word?, began: Bool) -> Bool
    #if QURAN_SYNC
    func presentReadingBookmarkMenu(for page: Page, in sourceView: UIView, at rect: CGRect)
    #endif
}

@MainActor
public final class ContentViewModel: ObservableObject {
    struct Deps {
        let analytics: AnalyticsLibrary
        let quranContentStatePreferences = QuranContentStatePreferences.shared
        let fontSizePreferences = FontSizePreferences.shared
        let selectedTranslationsPreferences = SelectedTranslationsPreferences.shared
        let lastPageUpdater: LastPageUpdater
        let quran: Quran

        let overlayService: VerseOverlayService

        let imageDataSourceBuilder: ContentImageBuilder
        let translationDataSourceBuilder: ContentTranslationBuilder
    }

    struct ContentLayout: Equatable {
        let quranMode: QuranMode
        let pagingStrategy: PagingStrategy
    }

    private struct LongPressData {
        let sourceView: UIView
        let startPosition: CGPoint
        var endPosition: CGPoint
        var startVerse: AyahNumber
        var endVerse: AyahNumber
    }

    // MARK: Lifecycle

    init(deps: Deps, input: QuranInput, scheduler: AnySchedulerOf<DispatchQueue> = .main) {
        self.deps = deps
        self.input = input

        visiblePages = [input.initialPage]

        let overlayService = deps.overlayService
        navigationHighlighter = NavigationHighlighter(overlayService: overlayService, scheduler: scheduler)
        _overlays = PublishedBinding(
            wrappedValue: overlayService.overlays,
            updates: overlayService.$overlays,
            set: { overlayService.overlays = $0 }
        )

        let contentStatePreferences = deps.quranContentStatePreferences
        _twoPagesEnabled = PublishedBinding(
            wrappedValue: contentStatePreferences.twoPagesEnabled,
            updates: contentStatePreferences.$twoPagesEnabled,
            set: { contentStatePreferences.twoPagesEnabled = $0 }
        )
        _quranMode = PublishedBinding(
            wrappedValue: contentStatePreferences.quranMode,
            updates: contentStatePreferences.$quranMode,
            set: { contentStatePreferences.quranMode = $0 }
        )
        _splitPageAndTranslation = PublishedBinding(
            wrappedValue: contentStatePreferences.splitPageAndTranslation,
            updates: contentStatePreferences.$splitPageAndTranslation,
            set: { contentStatePreferences.splitPageAndTranslation = $0 }
        )

        $overlays
            .zip($overlays.dropFirst())
            // `VerseOverlayService` publishes before storing; a page change that writes overlays
            // within that emission would be overwritten, so react once the change is stored.
            .receive(on: scheduler)
            .sink { [weak self] oldValue, newValue in
                if let ayah = newValue.verseToScrollTo(comparingTo: oldValue) {
                    self?.visiblePages = [ayah.page]
                }
            }
            .store(in: &cancellables)
        $quranMode
            .dropFirst()
            .sink { [weak self] _ in self?.updateQuranModeCrashContext() }
            .store(in: &cancellables)

        updateQuranModeCrashContext()

        configureInitialPage()
    }

    // MARK: Public

    /// My Stream's Mac reader selects ayahs; off everywhere else.
    public var selectsForHost = false

    @Published public var visiblePages: [Page] {
        didSet {
            visiblePagesUpdated()
        }
    }

    public func navigate(to page: Page) {
        visiblePages = [page]
    }

    /// Turns to `ayah` and highlights it for a moment.
    public func navigate(to ayah: AyahNumber, selecting: Bool = true) {
        // The page first: the highlighter forgets a verse that is not on the visible pages.
        visiblePages = [ayah.page]
        if selecting {
            selectForHost(ayah)
        }
        navigationHighlighter.navigate(to: ayah)
    }

    public func removeAyahMenuHighlight() {
        longPressData = nil
    }

    public func highlightTranslationVerse(_ verse: AyahNumber) {
        longPressData?.startVerse = verse
        longPressData?.endVerse = verse
    }

    public func highlightWord(_ word: Word?) {
        overlays.pointedWord = word
    }

    /// My Stream's voice follow checking a recitation: its marks and the words hidden ahead.
    public func showVoiceCheck(_ check: VoiceCheckOverlay?) {
        overlays.voiceCheck = check
    }

    /// My Stream's voice follow: the ayah being recited and, with Mark each word, the word in it.
    public func highlightRecitation(ayah: AyahNumber?, word: Word?) {
        if ayah != nil {
            navigationHighlighter.hide()
        }
        overlays.recitingVerse = ayah
        overlays.recitedWord = word
    }

    /// My Stream's Learn with the teacher: paints ayahs `from` to `to` as one selection, or none when both are nil.
    public func highlightLessonPiece(from: AyahNumber?, to: AyahNumber?) {
        guard let from, let to else {
            overlays.lessonPiece = []
            return
        }
        overlays.lessonPiece = from.array(to: to)
    }

    /// The frame, in the window, that ayahs `from` to `to` cover on the pages in view, or nil when none is on one.
    public func frame(ofAyahsFrom from: AyahNumber, to: AyahNumber) -> CGRect? {
        let verses = from.array(to: to).filter { shownPages.contains($0.page) }
        var union = CGRect.null
        for verse in verses {
            for action in geometryActions {
                if let frame = action.verseFrame(verse), !frame.isNull {
                    union = union.union(frame)
                }
            }
        }
        return union.isNull ? nil : union
    }

    public func highlightReadingAyah(_ ayah: AyahNumber?) {
        if ayah != nil {
            // Playback takes over scrolling; don't pull the reader back to the navigated verse when it stops.
            navigationHighlighter.hide()
        }
        overlays.playingVerses = [ayah].compactMap { $0 }
    }

    // MARK: Internal

    let deps: Deps
    weak var listener: ContentListener?

    @PublishedBinding var quranMode: QuranMode

    @PublishedBinding var twoPagesEnabled: Bool
    @PublishedBinding var splitPageAndTranslation: Bool
    @Published var geometryActions: [PageGeometryActions] = []
    #if QURAN_SYNC
    weak var menuSourceView: UIView?
    #endif

    @PublishedBinding var overlays: VerseOverlays

    /// The layout pages last appeared in; nil until they first appear.
    private(set) var contentLayout: ContentLayout?

    var pagingStrategy: PagingStrategy {
        twoPagesEnabled ? .doublePage : .singlePage
    }

    /// quran_android shows one page beside its translation where translations would take two pages.
    func showsPageBesideTranslation(in strategy: PagingStrategy) -> Bool {
        strategy == .doublePage && quranMode == .translation && splitPageAndTranslation
    }

    func onViewLongPressStarted(at point: CGPoint, sourceView: UIView, verse: AyahNumber) {
        navigationHighlighter.hide()
        selectForHost(verse)
        longPressData = LongPressData(
            sourceView: sourceView,
            startPosition: point,
            endPosition: point,
            startVerse: verse,
            endVerse: verse
        )
    }

    func onViewLongPressChanged(to point: CGPoint, verse: AyahNumber) {
        guard var longPressData else {
            return
        }
        longPressData.endVerse = verse
        self.longPressData = longPressData
    }

    func onViewLongPressEnded() {
        guard let longPressData, let selectedVerses else {
            return
        }
        listener?.presentAyahMenu(
            in: longPressData.sourceView,
            at: longPressData.startPosition,
            verses: selectedVerses
        )
    }

    func onViewLongPressCancelled() {
        longPressData = nil
    }

    func onViewPressUsed(on word: Word?, began: Bool) -> Bool {
        listener?.pressUsed(on: word, began: began) ?? false
    }

    func onUserWillBeginDragScroll() {
        navigationHighlighter.hide()
        listener?.userWillBeginDragScroll()
    }

    /// Scrolls content rebuilt for another mode or pagination to the navigated verse again.
    func onPageContentAppear(pagingStrategy: PagingStrategy) {
        let layout = ContentLayout(quranMode: quranMode, pagingStrategy: pagingStrategy)
        let former = contentLayout
        contentLayout = layout
        guard let former, former != layout else {
            return
        }
        navigationHighlighter.rearm()
        hostSelectionPagesChanged()
        // The shown pages can change with no page turn, so the host has to be told.
        if selectsForHost {
            onVisiblePageChanged()
        }
    }

    func onVisiblePageChanged() {
        listener?.contentViewDidChangeVisiblePage()
    }

    #if QURAN_SYNC
    func onAyahNumberTapped(_ ayah: AyahNumber, at globalPoint: CGPoint) {
        guard let sourceView = menuSourceView else {
            return
        }
        let point = sourceView.convert(globalPoint, from: nil)
        onViewLongPressStarted(at: point, sourceView: sourceView, verse: ayah)
        onViewLongPressEnded()
    }

    func onPageReadingBookmarkTapped(_ page: Page, at globalFrame: CGRect) {
        guard let sourceView = menuSourceView else {
            return
        }
        let rect = sourceView.convert(globalFrame, from: nil)
        listener?.presentReadingBookmarkMenu(for: page, in: sourceView, at: rect)
    }
    #endif

    // MARK: Private

    private var cancellables: Set<AnyCancellable> = []

    private let input: QuranInput
    private let navigationHighlighter: NavigationHighlighter

    private var longPressData: LongPressData? {
        didSet {
            overlays.selectedVerses = selectedVerses ?? []
        }
    }

    private var selectedVerses: [AyahNumber]? {
        guard let longPressData else {
            return nil
        }
        var start = longPressData.startVerse
        var end = longPressData.endVerse
        if end < start {
            swap(&start, &end)
        }
        return start.array(to: end)
    }

    private func configureInitialPage() {
        deps.lastPageUpdater.configure(initialPage: input.initialPage, lastPage: input.lastPage)
        navigationHighlighter.navigate(to: input.navigationAyah)
    }

    private func visiblePagesUpdated() {
        // Forget the navigation when the reader leaves its page.
        navigationHighlighter.visiblePagesChanged(to: visiblePages)
        hostSelectionPagesChanged()

        let pages = visiblePages
        let isTranslationView = deps.quranContentStatePreferences.quranMode == .translation
        updateQuranModeCrashContext()
        crashContext.setVisiblePages(pages.map(\.pageNumber))
        deps.analytics.showing(
            pages: pages,
            isTranslation: isTranslationView,
            numberOfSelectedTranslations: deps.selectedTranslationsPreferences.selectedTranslationIds.count,
            arabicFontSize: deps.fontSizePreferences.arabicFontSize,
            translationFontSize: deps.fontSizePreferences.translationFontSize
        )
        if isTranslationView {
            logger.info("Using translations \(deps.selectedTranslationsPreferences.selectedTranslationIds)")
        }

        updateLastPageTo(pages)
    }

    private func updateQuranModeCrashContext() {
        let mode = quranMode == .translation ? "translation" : "arabic"
        crashContext.setQuranMode(
            mode,
            selectedTranslationCount: deps.selectedTranslationsPreferences.selectedTranslationIds.count
        )
        if quranMode == .translation {
            crashContext.setActiveList(
                owner: "quran_translation",
                mode: "translations",
                generation: 0,
                sectionCount: visiblePages.count,
                rowCount: 0
            )
        } else {
            crashContext.clearActiveList(owner: "quran_translation")
        }
    }

    private func updateLastPageTo(_ pages: [Page]) {
        deps.lastPageUpdater.updateTo(pages: pages)
    }
}

private extension AnalyticsLibrary {
    func showing(
        pages: [Page],
        isTranslation: Bool,
        numberOfSelectedTranslations: Int,
        arabicFontSize: FontSize,
        translationFontSize: FontSize
    ) {
        logEvent("PageNumbers", value: pages.description)
        logEvent("PageIsTranslation", value: isTranslation.description)
        logEvent("PageViewingMode", value: isTranslation ? "Translation" : "Arabic")
        if isTranslation {
            logEvent("PageTranslationsNum", value: numberOfSelectedTranslations.description)
            logEvent("PageArabicFontSize", value: arabicFontSize.description)
            logEvent("PageTranslationFontSize", value: translationFontSize.description)
        }
    }
}
