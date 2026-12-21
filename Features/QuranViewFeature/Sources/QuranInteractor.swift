//
//  QuranInteractor.swift
//  Quran
//
//  Created by Afifi, Mohamed on 3/31/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import Analytics
import AnnotationsService
import AudioBannerFeature
import AudioDownloadsFeature
import AyahMenuFeature
#if QURAN_SYNC
import BookmarksFeature
#endif
import Combine
import Crashing
import FeaturesSupport
import MoreMenuFeature
import NoorUI
import NoteEditorFeature
#if QURAN_SYNC
import NotesFeature
#endif
import QuranAnnotations
import QuranContentFeature
import QuranKit
import QuranText
import QuranTextKit
import ReadingService
import SearchFeature
#if QURAN_SYNC
import ReadingBookmarkMenuFeature
#endif
import TranslationService
import TranslationsFeature
import TranslationVerseFeature
import UIKit
import UIx
import VLogging
import WordPointerFeature
import WordTextService

@MainActor
protocol QuranPresentable: UIViewController {
    var pagesView: UIView { get }

    func startHiddenBarsTimer()
    func hideBars()
    func refreshBarScrollEdgeInteractions()

    /// How far the reader's bars at the bottom, like the audio bar, reach above the window's bottom edge.
    var bottomBarsHeight: CGFloat { get }

    func setVisiblePages(_ pages: [Page])
    func setQuranMode(_ mode: QuranMode)
    func setFocusMode(_ isOn: Bool)
    func showMarkerPopup(_ text: String)
    func updateSupportedOrientations()
    #if QURAN_SYNC
    func updateReadingBookmark(_ bookmark: PlacedReadingBookmark?)
    #else
    func updateBookmark(_ isBookmarked: Bool)
    #endif

    func shareText(_ lines: [String], in sourceView: UIView, at point: CGPoint, completion: @escaping () -> Void)

    func presentMoreMenu(_ viewController: UIViewController, at anchor: CGRect?)
    func presentAyahMenu(_ viewController: UIViewController, in sourceView: UIView, at point: CGPoint)
    #if QURAN_SYNC
    func presentReadingBookmarkMenu(_ viewController: UIViewController)
    func presentReadingBookmarkMenu(_ viewController: UIViewController, in sourceView: UIView, at rect: CGRect)
    func presentBookmarkAyahs(_ viewController: UIViewController)
    func presentAyahNotes(_ viewController: UIViewController)
    #endif
    func presentTranslatedVerse(_ viewController: UIViewController, didDismiss: @escaping () -> Void)
    func presentAudioBanner(_ audioBanner: UIViewController)
    func presentWordPointer(_ viewController: UIViewController)
    func presentQuranContent(_ viewController: ContentViewController)
    func presentTranslationStrip(_ viewController: UIViewController)
    func presentReadingModeBar(_ viewController: UIViewController)
    func presentAutoTurn(_ controller: AutoTurnController)
    func presentVoiceFollowOverlay(_ viewController: UIViewController)
    func presentMemoriseBar(_ viewController: UIViewController?)
    func presentTeachBar(_ viewController: UIViewController?, atTop: Bool)
    func closeReader()
    func setAutoTurnChromeVisible(_ visible: Bool)
    func scrollPage(toFraction fraction: Double)
    func presentTranslationsSelection(_ viewController: UIViewController)
    func presentGoTo(_ viewController: UIViewController)
    func presentAudioManager(_ viewController: UIViewController)
    func presentSearch(_ viewController: UIViewController)
    func dismissSearch(completion: @escaping () -> Void)

    func dismissWordPointer(_ viewController: UIViewController)
    func dismissPresentedViewController(completion: (() -> Void)?)
}

@MainActor
final class QuranInteractor: WordPointerListener, ContentListener, NoteEditorListener,
    MoreMenuListener, AudioBannerListener, AyahMenuListener
{
    struct Deps {
        let quran: Quran
        let overlayService: VerseOverlayService
        let ayahMenuBuilder: AyahMenuBuilder
        let moreMenuBuilder: MoreMenuBuilder
        let audioBannerBuilder: AudioBannerBuilder
        let wordPointerBuilder: WordPointerBuilder
        let contentBuilder: ContentBuilder
        let translationsSelectionBuilder: TranslationsListBuilder
        let translationVerseBuilder: TranslationVerseBuilder
        let resources: ReadingResourcesService
        let annotationsObserver: QuranAnnotationsObserver
        #if QURAN_SYNC
        let ayahNotesBuilder: AyahNotesBuilder
        let bookmarkAyahsBuilder: BookmarkAyahsBuilder
        let noteService: MobileSyncNoteService
        let readingBookmarkMenuBuilder: ReadingBookmarkMenuBuilder
        #else
        let noteEditorBuilder: NoteEditorBuilder
        let analytics: AnalyticsLibrary
        let pageBookmarkService: PageBookmarkService
        let noteService: NoteService
        #endif
        var tagAyah: QuranAyahTagger?
        var shareCard: QuranAyahCardSharer?
        var choosePrint: QuranPrintChooser?
        var openAdvancedOptions: QuranAdvancedOptionsOpener?
        var openHelp: QuranAdvancedOptionsOpener?
        var voiceFollow: QuranVoiceFollow?
        var memorise: QuranMemorise?
        var teach: QuranTeach?
        var hostChrome: QuranHostChrome?
        var audioDownloadsBuilder: AudioDownloadsBuilder?
        var searchBuilder: SearchBuilder?
        var localTranslationsRetriever: LocalTranslationsRetriever?
    }

    // MARK: Lifecycle

    init(deps: Deps, input: QuranInput) {
        self.deps = deps
        self.input = input
        isWordPointerActive = WordTextPreferences.shared.isWordPointerActive
        logger.info("Quran: opening quran \(input)")
    }

    // MARK: Internal

    @Published var contentStatus: ContentStatusView.State?

    weak var presenter: QuranPresentable?

    // MARK: - Preferences

    var quranMode: QuranMode {
        contentStatePreferences.quranMode
    }

    var lockedOrientations: UIInterfaceOrientationMask? {
        ReaderOrientationLock.supportedOrientations(
            locked: contentStatePreferences.lockOrientation,
            landscape: contentStatePreferences.landscapeOrientation,
            idiom: UIDevice.current.userInterfaceIdiom
        )
    }

    /// quran_android names the print beside the page, but not while translations show.
    var printName: String? {
        quranMode == .arabic ? readingPreferences.reading.printName() : nil
    }

    var canSearch: Bool {
        deps.searchBuilder != nil
    }

    /// quran_android keeps focus mode for the reader's session only, under no preference.
    private(set) var isFocusModeOn = false

    // MARK: - Audio Banner

    var visiblePages: [Page] { contentViewModel?.visiblePages ?? [] }

    func start() {
        attachHostChromeIfNeeded()
        #if QURAN_SYNC
        deps.annotationsObserver.$readingBookmarks
            .receive(on: DispatchQueue.main) // sink after the bookmark property is updated
            .sink { [weak self] _ in self?.reloadPageBookmark() }
            .store(in: &cancellables)
        #else
        deps.pageBookmarkService.pageBookmarks(quran: deps.quran)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.pageBookmarks = $0 }
            .store(in: &cancellables)
        #endif

        deps.annotationsObserver.start()

        contentStatePreferences.$quranMode
            .sink { [weak self] _ in self?.onQuranModeUpdated() }
            .store(in: &cancellables)

        contentStatePreferences.$lockOrientation
            .merge(with: contentStatePreferences.$landscapeOrientation)
            .sink { [weak self] _ in self?.presenter?.updateSupportedOrientations() }
            .store(in: &cancellables)

        deps.resources.publisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                switch status {
                case .downloading(let progress):
                    self?.contentStatus = .downloading(progress: progress)
                case .error(let error):
                    self?.contentStatus = .error(error, retry: { [weak self] in
                        guard let self else { return }
                        contentStatus = .downloading(progress: 0)
                        hostLink?.changed()
                        Task {
                            await self.deps.resources.retry()
                        }
                    })
                case .ready:
                    self?.contentStatus = nil
                    self?.loadContent()
                }
                self?.hostLink?.changed()
            }
            .store(in: &cancellables)
    }

    // MARK: - Popover

    func didDismissPopover() {
        logger.info("Quran: dismiss popover")
        contentViewModel?.removeAyahMenuHighlight()
    }

    // MARK: - More Menu

    func onMoreBarButtonTapped(anchor: CGRect? = nil) {
        logger.info("Quran: more bar button tapped")
        var state = MoreMenuControlsState()
        state.wordPointer = readingPreferences.reading.supportsWordPositions ? .conditional : .alwaysOff
        state.linePageDisplay = readingPreferences.reading == .indoPak ? .conditional : .alwaysOff
        // TODO: Enable vertical scrolling.
        state.verticalScrolling = .alwaysOff
        state.goTo = .alwaysOn
        state.splitPageAndTranslation = .conditional
        state.audioManager = deps.audioDownloadsBuilder == nil ? .alwaysOff : .alwaysOn
        state.search = deps.searchBuilder == nil ? .alwaysOff : .alwaysOn
        state.mushafPrint = deps.choosePrint == nil ? .alwaysOff : .alwaysOn
        state.orientationLock = ReaderOrientationLock.isAvailable(on: UIDevice.current.userInterfaceIdiom) ? .alwaysOn : .alwaysOff
        // quran_android's settings list Translations whichever mode the reader is in.
        state.translationsSelection = .alwaysOn
        state.focusMode = .alwaysOn
        state.autoTurn = autoTurn == nil ? .alwaysOff : .conditional
        state.voiceFollow = isVoiceFollowAvailable ? .conditional : .alwaysOff
        state.teach = isTeachFromPageAvailable ? .conditional : .alwaysOff
        state.advancedOptions = deps.openAdvancedOptions == nil ? .alwaysOff : .alwaysOn
        state.help = deps.openHelp == nil ? .alwaysOff : .alwaysOn
        let model = MoreMenuModel(isWordPointerActive: isWordPointerActive, isFocusModeActive: isFocusModeOn, state: state)
        let viewController = deps.moreMenuBuilder.build(withListener: self, model: model)
        presenter?.presentMoreMenu(viewController, at: anchor)
    }

    func onQuranModeUpdated() {
        hostLink?.changed()
        if quranMode == .translation {
            autoTurn?.stopQuietly()
            deps.voiceFollow?.readerLeaving()
        }
        memoriseReader?.translationShowingChanged(quranMode == .translation)
        teachReader?.translationShowingChanged(quranMode == .translation)
        presenter?.setVisiblePages(visiblePages)
        presenter?.setQuranMode(quranMode)
        let noTranslationsSelected = selectedTranslationsPreferences.selectedTranslationIds.isEmpty
        if quranMode == .translation, noTranslationsSelected {
            presentTranslationsSelection()
        }
    }

    func onTranslationsSelectionsTapped() {
        presentTranslationsSelection()
    }

    // MARK: - Reader Bar

    /// quran_android's Show Translation and Show Quran.
    func toggleQuranMode() {
        logger.info("Quran: toggle quran mode from \(quranMode)")
        contentStatePreferences.quranMode = quranMode == .arabic ? .translation : .arabic
    }

    func onThemeSettingsTapped() {
        logger.info("Quran: theme settings tapped")
        let openAdvancedOptions: (() -> Void)? = deps.openAdvancedOptions == nil ? nil : { [weak self] in
            self?.onAdvancedOptionsTapped()
        }
        let controller = deps.moreMenuBuilder.buildThemeSettings(
            showFontSize: quranMode == .translation,
            showArabicFontSize: contentStatePreferences.showArabicInTranslation,
            openAdvancedOptions: openAdvancedOptions
        )
        presenter?.dismissPresentedViewController { [weak self] in
            self?.presenter?.present(controller, animated: true)
        }
    }

    func onAdvancedOptionsTapped() {
        guard let openAdvancedOptions = deps.openAdvancedOptions else {
            return
        }
        logger.info("Quran: advanced options tapped")
        presenter?.dismissPresentedViewController { [weak self] in
            if let presenter = self?.presenter {
                openAdvancedOptions(presenter)
            }
        }
    }

    func onHelpTapped() {
        guard let openHelp = deps.openHelp else {
            return
        }
        logger.info("Quran: help tapped")
        presenter?.dismissPresentedViewController { [weak self] in
            if let presenter = self?.presenter {
                openHelp(presenter)
            }
        }
    }

    /// My Stream's Android More menu Auto page turn, the same as the reading bar's button.
    func onAutoTurnTapped() {
        presenter?.dismissPresentedViewController { [weak self] in
            self?.autoTurn?.onStartRequested()
        }
    }

    /// My Stream's Android More menu Voice follow settings: the same sheet as the mic's.
    func onVoiceFollowSettingsTapped() {
        presenter?.dismissPresentedViewController { [weak self] in
            self?.deps.voiceFollow?.settingsTapped()
        }
    }

    func onFocusModeUpdated(to isFocusModeActive: Bool) {
        logger.info("Quran: focus mode \(isFocusModeActive)")
        isFocusModeOn = isFocusModeActive
        hostLink?.changed()
        presenter?.dismissPresentedViewController { [weak self] in
            self?.presenter?.setFocusMode(isFocusModeActive)
        }
    }

    /// quran_android's reader menu searches too; a result turns this reader to it.
    func onSearchTapped() {
        guard let builder = deps.searchBuilder else {
            return
        }
        let navigator = ReaderSearchNavigator { [weak self] page, ayah in
            self?.presenter?.dismissSearch {
                if let ayah {
                    self?.contentViewModel?.navigate(to: ayah)
                } else {
                    self?.contentViewModel?.navigate(to: page)
                }
            }
        }
        searchNavigator = navigator
        presenter?.dismissPresentedViewController { [weak self] in
            self?.presenter?.presentSearch(builder.build(withListener: navigator))
        }
    }

    func onMushafPrintTapped() {
        guard let choosePrint = deps.choosePrint, let page = visiblePages.min() else {
            return
        }
        presenter?.dismissPresentedViewController { [weak self] in
            if let presenter = self?.presenter {
                choosePrint(page, presenter)
            }
        }
    }

    func onAudioManagerTapped() {
        guard let builder = deps.audioDownloadsBuilder else {
            return
        }
        presenter?.dismissPresentedViewController { [weak self] in
            self?.presenter?.presentAudioManager(builder.build(showsStreamingToggle: true))
        }
    }

    func onGoToTapped() {
        presenter?.dismissPresentedViewController { [weak self] in
            self?.presentGoTo()
        }
    }

    /// Turns to a link's target, as quran_android's forwarder does, once whatever the reader shows is closed.
    func navigate(to target: QuranGoToTarget) {
        logger.info("Quran: navigate to \(target)")
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            self?.goTo(target)
        }
    }

    func highlightReadingAyah(_ ayah: AyahNumber?) {
        logger.info("Quran: highlight reading verse \(ayah?.nonLocalizedDescription ?? "nil")")
        contentViewModel?.highlightReadingAyah(ayah)
    }

    // MARK: - Ayah Menu

    func playAudio(_ from: AyahNumber, to: AyahNumber?, repeatVerses: Bool) {
        Task { @MainActor in // TODO: remove
            audioBanner?.play(from: from, to: to, repeatVerses: repeatVerses)
        }
    }

    func deleteNotes(in verses: [AyahNumber]) async {
        #if QURAN_SYNC
        let noteService = deps.noteService
        let notesToDelete = notesInteractingVerses(verses)
        if !notesToDelete.isEmpty {
            // The ayah menu may still be dismissing; presenting during that would be dropped.
            presenter?.dismissPresentedViewController {
                self.presenter?.confirmNoteDelete(
                    delete: { [weak self] in
                        do {
                            self?.contentViewModel?.removeAyahMenuHighlight()
                            for note in notesToDelete {
                                try await noteService.removeNote(note)
                            }
                        } catch {
                            crasher.recordError(error, reason: "Failed to delete synced notes")
                        }
                    },
                    cancel: { self.contentViewModel?.removeAyahMenuHighlight() }
                )
            }
        }
        #else
        let notes = notesInteractingVerses(verses)
        let containsText = notes.contains { note in
            !(note.text ?? "").isEmpty
        }
        if containsText {
            // confirm deletion first if there is text, once the ayah menu finishes dismissing
            presenter?.dismissPresentedViewController {
                self.presenter?.confirmNoteDelete(
                    delete: { await self.forceDeleteNotes(notes, verses: verses) },
                    cancel: { self.contentViewModel?.removeAyahMenuHighlight() }
                )
            }
        } else {
            // delete highlight
            await forceDeleteNotes(notes, verses: verses)
        }
        #endif
    }

    func shareText(_ lines: [String], in sourceView: UIView, at point: CGPoint) {
        logger.info("Quran: share text")
        dismissAyahMenu()
        presenter?.dismissPresentedViewController { [weak self] in
            self?.presenter?.shareText(lines, in: sourceView, at: point, completion: {})
        }
    }

    func showError(_ error: Error) {
        logger.info("Quran: show ayah menu error")
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            self?.presenter?.showErrorAlert(error: error)
        }
    }

    #if QURAN_SYNC
    func showNotes(for verses: [AyahNumber], addingNewNote: Bool) async {
        logger.info("Quran: show ayah notes. Verses: \(verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            guard let self else {
                return
            }
            let viewController = deps.ayahNotesBuilder.build(
                verses: verses,
                presentsNewNote: addingNewNote
            )
            presenter?.presentAyahNotes(viewController)
        }
    }

    #else
    func showNoteEditor(for verses: [AyahNumber]) async {
        let notes = notesInteractingVerses(verses)
        if let note = notes.first {
            presentNoteEditor(note: note)
            return
        }
        do {
            let color = deps.noteService.color(from: notes)
            let note = try await deps.noteService.updateHighlight(verses: verses, color: color, quran: deps.quran)
            presentNoteEditor(note: note)
        } catch {
            crasher.recordError(error, reason: "Failed to prepare note editor")
        }
    }
    #endif

    #if QURAN_SYNC
    func showCollectionEditor(for verses: [AyahNumber]) {
        logger.info("Quran: show bookmark editor. Verses: \(verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            guard let self else {
                return
            }
            let viewController = deps.bookmarkAyahsBuilder.build(
                verses: verses,
                collections: deps.annotationsObserver.collections,
                highlights: deps.overlayService.overlays.colorHighlights
            )
            presenter?.presentBookmarkAyahs(viewController)
        }
    }

    func showReadingBookmarkMenu(
        for ayah: AyahNumber,
        in sourceView: UIView,
        at point: CGPoint
    ) {
        let viewController = deps.readingBookmarkMenuBuilder.build(
            ayah: ayah,
            bottomBarsHeight: presenterBottomBarsHeight
        )
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            self?.presenter?.presentAyahMenu(viewController, in: sourceView, at: point)
        }
    }
    #endif

    func dismissNoteEditor() {
        logger.info("Quran: dismiss note editor")
        presenter?.dismiss(animated: true)
    }

    func showTranslation(_ verses: [AyahNumber]) {
        guard let verse = verses.first else {
            return
        }

        let viewController = deps.translationVerseBuilder.build(
            startingVerse: verse,
            actions: .init(updateCurrentVerseTo: { [weak self] verse in
                self?.contentViewModel?.highlightTranslationVerse(verse)
            })
        )
        presenter?.dismissPresentedViewController {
            self.presenter?.presentTranslatedVerse(viewController) { [weak self] in
                self?.contentViewModel?.removeAyahMenuHighlight()
            }
        }
    }

    func presentAyahMenu(in sourceView: UIView, at point: CGPoint, verses: [AyahNumber]) {
        logger.info("Quran: present ayah menu, verses: \(verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        // A long press on an ayah holds the page while auto turn runs, and voice follow carries on from it.
        autoTurn?.pauseIfRunning()
        if let ayah = verses.first {
            deps.voiceFollow?.ayahPicked(ayah)
        }
        #if QURAN_SYNC
        let colorHighlights = deps.overlayService.overlays.colorHighlights
        let bookmarkedVerses = Set(deps.annotationsObserver.collections.flatMap { collection in
            collection.bookmarks.map(\.ayah)
        })
        #endif
        #if QURAN_SYNC
        var input = AyahMenuInput(
            sourceView: sourceView,
            pointInView: point,
            verses: verses,
            notes: notesInteractingVerses(verses),
            highlightVerses: colorHighlights,
            bookmarkedVerses: bookmarkedVerses,
            readingBookmark: verses.count == 1
                ? deps.annotationsObserver.latestReadingBookmark(at: [.ayah(verses[0])])
                : nil
        )
        #else
        var input = AyahMenuInput(
            sourceView: sourceView,
            pointInView: point,
            verses: verses,
            notes: notesInteractingVerses(verses)
        )
        #endif
        input.canTag = deps.tagAyah != nil
        input.canShareCard = deps.shareCard != nil
        input.canShareText = ![.warsh, .qaloon].contains(readingPreferences.reading)
        input.canRecite = isVoiceFollowAvailable && quranMode == .arabic
        input.canLearn = isTeachFromHereAvailable
        let ayahMenuViewController = deps.ayahMenuBuilder.build(withListener: self, input: input)
        presenter?.presentAyahMenu(ayahMenuViewController, in: sourceView, at: point)
    }

    /// quran_android tags the first ayah of a selection.
    func tagVerses(_ verses: [AyahNumber]) {
        guard let tagAyah = deps.tagAyah, let ayah = verses.first else {
            return
        }
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            if let presenter = self?.presenter {
                tagAyah(ayah, presenter)
            }
        }
    }

    func shareCard(_ card: ShareableVerseCard) {
        guard let shareCard = deps.shareCard else {
            return
        }
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            if let presenter = self?.presenter {
                shareCard(card, presenter)
            }
        }
    }

    /// My Stream's Android Follow my recitation from here, on the first ayah of a selection.
    func reciteFromHere(_ verses: [AyahNumber]) {
        guard let ayah = verses.first else {
            return
        }
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            self?.deps.voiceFollow?.reciteFromHere(ayah)
        }
    }

    func dismissAyahMenu() {
        logger.info("Quran: dismiss ayah menu")
        presenter?.dismissPresentedViewController(completion: nil)
        contentViewModel?.removeAyahMenuHighlight()
    }

    // MARK: - Auto Page Turn

    /// Set once the content loads; the reading bar's button and the More menu row start it.
    private(set) var autoTurn: AutoTurnController?

    /// A tap on the page pauses or carries on while auto turn runs, instead of showing the bars.
    func autoTurnUsesPageTap() -> Bool {
        autoTurn?.onPageTapped() ?? false
    }

    /// Back while auto turn runs stops it and stays on the page reached.
    func autoTurnUsesBack() -> Bool {
        autoTurn?.onBackRequested() ?? false
    }

    func stopAutoTurnQuietly() {
        autoTurn?.stopQuietly()
    }

    // MARK: - Voice Follow

    /// The mic on the reading bar, the More menu row and the ayah menu row show for this print.
    var isVoiceFollowAvailable: Bool {
        deps.voiceFollow?.isAvailable(readingPreferences.reading) ?? false
    }

    var isVoiceFollowActive: Bool {
        deps.voiceFollow?.isActive() ?? false
    }

    func voiceFollowUsesPageTap(at point: CGPoint) -> Bool {
        guard let voiceFollow = deps.voiceFollow else {
            return false
        }
        return voiceFollow.pageTapped(contentViewController?.word(near: point), point)
    }

    func voiceFollowReaderShown() {
        deps.voiceFollow?.readerShown()
    }

    /// A press and hold on a line voice follow hides shows it, and opens no ayah menu.
    func pressUsed(on word: Word?, began: Bool) -> Bool {
        deps.voiceFollow?.hiddenLinePress(word, began) ?? false
    }

    func voiceFollowUsesBack() -> Bool {
        deps.voiceFollow?.backTapped() ?? false
    }

    func stopVoiceFollowQuietly() {
        deps.voiceFollow?.readerLeaving()
    }

    // MARK: - Memorise

    /// Closed, or replaced by another reader: Memorise lets this one go, once.
    func readerLeftForGood() {
        leaveTeach()
        guard let memorise = deps.memorise, memoriseReader != nil else {
            return
        }
        memoriseReader = nil
        memorise.readerLeaving()
    }

    // MARK: - Word Pointer

    func onWordPointerPanBegan() {
        presenter?.hideBars()
    }

    func word(at point: CGPoint) -> Word? {
        contentViewController?.word(at: point)
    }

    func highlightWord(_ word: Word?) {
        contentViewModel?.highlightWord(word)
    }

    func onIsWordPointerActiveUpdated(to isWordPointerActive: Bool) {
        self.isWordPointerActive = isWordPointerActive
        wordTextPreferences.isWordPointerActive = isWordPointerActive
        if isWordPointerActive {
            if let presenter {
                showWordPointer(referenceView: presenter.pagesView)
            }
        } else {
            hideWordPointer()
        }
    }

    func userWillBeginDragScroll() {
        logger.info("Quran: userWillBeginDragScroll")
        presenter?.hideBars()
    }

    func contentViewDidChangeVisiblePage() {
        presenter?.refreshBarScrollEdgeInteractions()
    }

    #if QURAN_SYNC
    func onReadingBookmarkMenuTapped() {
        guard let firstPage = visiblePages.min() else {
            logger.info("Quran: ignore reading bookmarks tap when no visible pages")
            return
        }
        let viewController = deps.readingBookmarkMenuBuilder.build(
            page: firstPage,
            pages: visiblePages,
            bottomBarsHeight: presenterBottomBarsHeight
        )
        presenter?.presentReadingBookmarkMenu(viewController)
    }

    func presentReadingBookmarkMenu(for page: Page, in sourceView: UIView, at rect: CGRect) {
        logger.info("Quran: present reading bookmarks from page \(page.pageNumber) ribbon")
        let viewController = deps.readingBookmarkMenuBuilder.build(
            page: page,
            pages: visiblePages,
            bottomBarsHeight: presenterBottomBarsHeight
        )
        presenter?.presentReadingBookmarkMenu(viewController, in: sourceView, at: rect)
    }
    #else
    func toogleBookmark() async {
        guard !isBookmarkMutationInFlight else {
            logger.info("Quran: ignore bookmark tap while mutation is in progress")
            return
        }
        isBookmarkMutationInFlight = true
        defer { isBookmarkMutationInFlight = false }

        logger.info("Quran: onBookmarkBarButtonTapped")
        guard let page = visiblePages.bookmarkPage else {
            return
        }

        do {
            if let bookmark = pageBookmarks.first(where: { $0.page == page }) {
                deps.analytics.removeBookmarkPage(page)
                try await deps.pageBookmarkService.removePageBookmark(bookmark)
            } else {
                deps.analytics.bookmarkPage(page)
                try await deps.pageBookmarkService.insertPageBookmark(page)
            }
        } catch {
            crasher.recordError(error, reason: "Failed to toggle page bookmark")
        }
    }
    #endif

    // MARK: Private

    let readingPreferences = ReadingPreferences.shared
    private let contentStatePreferences = QuranContentStatePreferences.shared
    private let selectedTranslationsPreferences = SelectedTranslationsPreferences.shared
    private let wordTextPreferences = WordTextPreferences.shared

    var deps: Deps
    private let input: QuranInput
    var audioBanner: AudioBannerViewModel?
    private var hasTranslationStrip = false
    private var hasReadingModeBar = false
    private var hasVoiceFollow = false
    var memoriseReader: QuranMemoriseReader?
    private var hasMemorise = false
    var teachReader: QuranTeachReader?
    var hostLink: QuranHostReader?
    var hasTeach = false
    var teachTeacherName: String?
    var readerAppeared = false
    var appIsActive = true
    var teachCancellables: Set<AnyCancellable> = []
    /// The content loads again when its resources do, which must not play again.
    private var didPlayOnOpen = false
    private var cancellables: Set<AnyCancellable> = []
    private var isWordPointerActive: Bool
    private var wordPointer: WordPointerViewController?

    private var visiblePageCancellable: AnyCancellable?
    private var recitationCancellable: AnyCancellable?
    /// The pages auto turn last timed, so only a real page change starts the time again.
    private var autoTurnPages: [Page] = []
    private var markerPopup = QuranMarkerPopup()
    /// Search holds its navigator weakly.
    private var searchNavigator: ReaderSearchNavigator?

    private var contentViewController: ContentViewController?

    var contentViewModel: ContentViewModel? {
        didSet {
            visiblePageCancellable = contentViewModel?.$visiblePages
                .sink { [weak self] in self?.setVisiblePages($0) }
        }
    }

    private var presenterBottomBarsHeight: @MainActor () -> CGFloat {
        { [weak presenter] in presenter?.bottomBarsHeight ?? 0 }
    }

    #if !QURAN_SYNC
    private var isBookmarkMutationInFlight = false
    private var pageBookmarks: [PageBookmark] = [] {
        didSet {
            reloadPageBookmark()
        }
    }
    #endif

    private func setVisiblePages(_ pages: [Page]) {
        logger.info("Quran: set visible pages \(pages)")
        if pages != autoTurnPages {
            autoTurnPages = pages
            autoTurn?.onPageShown()
            deps.voiceFollow?.pagesShown(pages)
        }
        presenter?.setVisiblePages(pages)
        hostLink?.changed()
        showPageBookmarkIfNeeded(for: pages)
        if let marker = markerPopup.marker(forVisiblePages: pages), contentStatePreferences.displayMarkerPopup {
            presenter?.showMarkerPopup(marker)
        }
    }

    private func loadContent() {
        let (viewController, viewModel) = deps.audioBannerBuilder.build(
            withListener: self,
            bottomBarsHeight: presenterBottomBarsHeight
        )
        audioBanner = viewModel
        bindHostAudio(to: viewModel)
        applyTeachHooks(to: viewModel)
        presenter?.presentAudioBanner(viewController)
        recitationCancellable = viewModel.isRecitingPublisher
            .filter { $0 }
            .sink { [weak self] _ in
                self?.autoTurn?.onRecitationStarted()
                self?.deps.voiceFollow?.recitationStarted()
            }
        presentAutoTurnIfNeeded()
        if input.autoPlay, !didPlayOnOpen {
            didPlayOnOpen = true
            viewModel.playOnOpen()
        }

        (contentViewController, contentViewModel) = presentQuranContent(with: input)
        attachVoiceFollowIfNeeded()
        presentTranslationStripIfNeeded()
        presentReadingModeBarIfNeeded()
        attachMemoriseIfNeeded()
        attachTeachIfNeeded()
        presenter?.startHiddenBarsTimer()
        restoreWordPointerIfNeeded()
    }

    private func presentTranslationStripIfNeeded() {
        guard !hasTranslationStrip else {
            return
        }
        hasTranslationStrip = true
        let strip = TranslationStripBuilder.build(localTranslationsRetriever: deps.localTranslationsRetriever) { [weak self] in
            self?.presentTranslationsSelection()
        }
        presenter?.presentTranslationStrip(strip)
    }

    private func presentReadingModeBarIfNeeded() {
        guard !hasReadingModeBar, !isHostChromeOn else {
            return
        }
        hasReadingModeBar = true
        let voiceFollowMic: ReadingModeBarVoiceFollow? = deps.voiceFollow.map { voiceFollow in
            ReadingModeBarVoiceFollow(
                isAvailable: { [weak self] in self?.isVoiceFollowAvailable ?? false },
                tapped: { voiceFollow.micTapped() }
            )
        }
        presenter?.presentReadingModeBar(ReadingModeBarBuilder.build(autoTurn: autoTurn, voiceFollow: voiceFollowMic))
    }

    /// Hands voice follow the reader once its pages are here; the content can load again, which keeps it.
    private func attachVoiceFollowIfNeeded() {
        guard let voiceFollow = deps.voiceFollow, !hasVoiceFollow else {
            return
        }
        hasVoiceFollow = true
        let contentBuilder = deps.contentBuilder
        let reader = QuranVoiceFollowReader(
            quran: deps.quran,
            reading: readingPreferences.reading,
            visiblePages: { [weak self] in self?.visiblePages ?? [] },
            show: { [weak self] in self?.contentViewModel?.navigate(to: $0) },
            setBarsVisible: { [weak self] in self?.presenter?.setAutoTurnChromeVisible($0) },
            highlight: { [weak self] in self?.contentViewModel?.highlightRecitation(ayah: $0, word: $1) },
            stopOtherPageTurners: { [weak self] in
                self?.autoTurn?.stopQuietly()
                self?.audioBanner?.stopRecitation()
            },
            presenter: { [weak self] in self?.presenter },
            setOverlay: { [weak self] in self?.presenter?.presentVoiceFollowOverlay($0) },
            showMessage: { [weak self] in self?.presenter?.showMarkerPopup($0) },
            setCheck: { [weak self] in self?.contentViewModel?.showVoiceCheck($0) },
            play: { [weak self] in self?.audioBanner?.play(from: $0, to: $0, repeatVerses: false) },
            loadPageRows: { await contentBuilder.pageRows() }
        )
        voiceFollow.attach(reader)
    }

    /// Hands Memorise the reader once its pages and bars are here; the content can load again, which keeps it.
    private func attachMemoriseIfNeeded() {
        guard let memorise = deps.memorise, !hasMemorise else {
            return
        }
        hasMemorise = true
        let reader = QuranMemoriseReader(
            quran: deps.quran,
            reading: readingPreferences.reading,
            isTranslationShowing: { [weak self] in self?.quranMode == .translation },
            presenter: { [weak self] in self?.presenter },
            show: { [weak self] ayah in
                guard let self, !visiblePages.contains(ayah.page) else {
                    return
                }
                contentViewModel?.navigate(to: ayah.page)
            },
            play: { [weak self] from, to, verseRuns, events in
                self?.audioBanner?.playForHost(from: from, to: to, verseRuns: verseRuns, events: events)
            },
            pause: { [weak self] in self?.audioBanner?.pauseRecitation() },
            resume: { [weak self] in self?.audioBanner?.resumeRecitation() },
            stop: { [weak self] in self?.audioBanner?.stopHostPlayback() },
            setBar: { [weak self] in self?.presenter?.presentMemoriseBar($0) },
            end: { [weak self] in
                self?.memoriseReader = nil
                self?.hostLink?.changed()
            },
            close: { [weak self] in self?.presenter?.closeReader() }
        )
        memoriseReader = reader
        memorise.attach(reader)
    }

    private func presentAutoTurnIfNeeded() {
        guard autoTurn == nil else {
            return
        }
        let contentBuilder = deps.contentBuilder
        let controller = AutoTurnController(host: AutoTurnHost(
            visiblePages: { [weak self] in self?.visiblePages.map(\.pageNumber).sorted() ?? [] },
            turnToNextPage: { [weak self] in self?.turnToNextPage() ?? false },
            setChromeVisible: { [weak self] in self?.presenter?.setAutoTurnChromeVisible($0) },
            isRecitationPlaying: { [weak self] in self?.audioBanner?.isReciting ?? false },
            loadWordsPerPage: { await contentBuilder.glyphCountsPerPage() },
            scrollPage: { [weak self] in self?.presenter?.scrollPage(toFraction: $0) },
            showMessage: { [weak self] in self?.presenter?.showMarkerPopup($0) },
            presentSheet: { [weak self] sheet in
                self?.presenter?.dismissPresentedViewController {
                    self?.presenter?.present(sheet, animated: true)
                }
            },
            onStarting: { [weak self] in self?.deps.voiceFollow?.autoTurnStarted() }
        ))
        autoTurn = controller
        presenter?.presentAutoTurn(controller)
    }

    /// The next page after the last one showing, or false at the end of the Mushaf.
    private func turnToNextPage() -> Bool {
        guard let next = visiblePages.max()?.next else {
            return false
        }
        contentViewModel?.navigate(to: next)
        return true
    }

    private func restoreWordPointerIfNeeded() {
        guard isWordPointerActive, readingPreferences.reading.supportsWordPositions, let presenter else {
            return
        }
        showWordPointer(referenceView: presenter.pagesView)
    }

    private func presentGoTo() {
        guard let start = visiblePages.min() else {
            return
        }
        let controller = QuranGoToBuilder().build(start: start) { [weak self] target in
            logger.info("Quran: go to \(target)")
            self?.presenter?.dismissPresentedViewController {
                self?.goTo(target)
            }
        }
        presenter?.presentGoTo(controller)
    }

    private func goTo(_ target: QuranGoToTarget) {
        switch target {
        case .page(let page):
            contentViewModel?.navigate(to: page)
        case .ayah(let ayah):
            contentViewModel?.navigate(to: ayah)
        }
    }

    private func presentTranslationsSelection() {
        presenter?.dismissPresentedViewController {
            let controller = self.deps.translationsSelectionBuilder.build()
            self.presenter?.presentTranslationsSelection(controller)
        }
    }

    #if !QURAN_SYNC
    private func forceDeleteNotes(_ notes: [Note], verses: [AyahNumber]) async {
        contentViewModel?.removeAyahMenuHighlight()
        do {
            try await deps.noteService.removeNotes(with: verses)
        } catch {
            crasher.recordError(error, reason: "Failed to remove notes")
        }
    }
    #endif

    private func notesInteractingVerses(_ verses: [AyahNumber]) -> [Note] {
        deps.annotationsObserver.notes(interacting: verses)
    }

    #if !QURAN_SYNC
    private func presentNoteEditor(note: Note) {
        dismissAyahMenu()
        presenter?.rotateToPortraitIfPhone()
        let viewController = deps.noteEditorBuilder.build(withListener: self, note: note)
        presenter?.dismissPresentedViewController { [weak self] in
            self?.presenter?.present(viewController, animated: true)
        }
    }
    #endif

    private func dismissWordPointer() {
        logger.info("Quran: dismiss word pointer")
        guard let viewController = wordPointer else {
            return
        }
        presenter?.dismissWordPointer(viewController)
        wordPointer = nil
    }

    private func showWordPointer(referenceView: UIView) {
        logger.info("Quran: show word pointer")
        presentWordPointerIfNeeded()
        wordPointer?.showWordPointer(referenceView: referenceView)
    }

    private func hideWordPointer() {
        logger.info("Quran: hide word pointer")
        wordPointer?.hideWordPointer { self.dismissWordPointer() }
    }

    private func presentWordPointerIfNeeded() {
        guard wordPointer == nil else {
            return
        }
        let viewController = deps.wordPointerBuilder.build(withListener: self)
        wordPointer = viewController
        presenter?.presentWordPointer(viewController)
    }

    // MARK: - Quran Content

    private func presentQuranContent(with input: QuranInput) -> (ContentViewController, ContentViewModel) {
        let (viewController, contentViewModel) = deps.contentBuilder.build(withListener: self, input: input)
        presenter?.presentQuranContent(viewController)
        return (viewController, contentViewModel)
    }

    // MARK: - Page Bookmark

    private func reloadPageBookmark() {
        logger.info("Quran: reloadPageBookmark")
        if !visiblePages.isEmpty {
            showPageBookmarkIfNeeded(for: visiblePages)
        }
    }

    #if !QURAN_SYNC
    func bookmarked(_ pages: [Page]) -> Bool {
        let visibleBookmarks = pageBookmarks.filter { pages.contains($0.page) }
        return !visibleBookmarks.isEmpty
    }
    #endif

    private func showPageBookmarkIfNeeded(for pages: [Page]) {
        hostLink?.changed()
        #if QURAN_SYNC
        let placements = pages.map(PlacedReadingBookmark.Placement.page)
        let bookmark = deps.annotationsObserver.latestReadingBookmark(at: placements)
        presenter?.updateReadingBookmark(bookmark)
        #else
        presenter?.updateBookmark(bookmarked(pages))
        #endif
    }
}

private extension AnalyticsLibrary {
    func bookmarkPage(_ page: Page) {
        logEvent("BookmarkPage", value: page.pageNumber.description)
    }
}
