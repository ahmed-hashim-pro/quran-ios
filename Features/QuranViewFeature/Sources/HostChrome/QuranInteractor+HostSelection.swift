//
//  QuranInteractor+HostSelection.swift
//  QuranEngine
//

import AnnotationsService
import AyahMenuFeature
import Combine
import Crashing
import QuranAnnotations
import QuranKit
import QuranTextKit
import TranslationService
import UIKit
import VLogging

extension QuranInteractor {
    // MARK: Internal

    func ayahMenuInput(for verses: [AyahNumber], in sourceView: UIView, at point: CGPoint) -> AyahMenuInput {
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
        input.canShowTafsir = deps.showTafsir != nil
        input.canShareCard = deps.shareCard != nil
        input.canShareText = ![.warsh, .qaloon].contains(readingPreferences.reading)
        input.canRecite = isVoiceFollowAvailable && quranMode == .arabic
        input.canLearn = isTeachFromHereAvailable
        return input
    }

    /// Whether the host's selection took a tap on the page, which then leaves the bars alone.
    func hostTapUsed(at point: CGPoint) -> Bool {
        guard isHostChromeOn, hostLink?.state?.busy == QuranHostBusy.none else {
            return false
        }
        switch QuranHostTap.on(contentViewController?.verse(at: point), selected: contentViewModel?.hostSelection) {
        case .select(let verse): contentViewModel?.selectForHost(verse)
        case .clear: contentViewModel?.selectForHost(nil)
        case .unused: return false
        }
        return true
    }

    /// Each load of the content brings a new content view model; the subscriptions are the link's, kept once.
    func attachHostSelectionIfNeeded() {
        guard isHostChromeOn, let link = hostLink, let contentViewModel else {
            return
        }
        contentViewModel.selectsForHost = true
        // The content turned to it before it could select, and a selection from before a reload is stale.
        contentViewModel.selectForHost(input.selectedOnOpening)
        guard link.selectionCancellables.isEmpty else {
            return
        }
        deps.overlayService.$overlays
            .map(\.hostSelection)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.hostLink?.changed() }
            .store(in: &link.selectionCancellables)
        SelectedTranslationsPreferences.shared.$selectedTranslationIds
            .sink { [weak self] _ in self?.hostLink?.changed() }
            .store(in: &link.selectionCancellables)
    }

    func navigate(to ayah: AyahNumber, selecting: Bool) {
        guard isHostChromeOn, !selecting else {
            navigate(to: .ayah(ayah))
            return
        }
        logger.info("Quran: navigate to \(ayah.nonLocalizedDescription) without selecting")
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            self?.contentViewModel?.navigate(to: ayah, selecting: false)
        }
    }

    func hostSelection() -> QuranHostSelection? {
        guard isHostChromeOn, let verse = contentViewModel?.hostSelection else {
            return nil
        }
        let menu = selectionActions(for: verse)
        let conditions: [(QuranHostAyahAction, Bool)] = [
            (.play, true),
            (.tag, menu.canTag),
            (.copy, menu.canCopy),
            (.shareText, menu.canShareText),
            (.shareImage, menu.canShareImage),
            (.translation, menu.canShowTranslation),
            (.menu, true),
        ]
        return QuranHostSelection(
            verse: verse,
            page: contentViewModel?.hostSelectionPage ?? verse.page,
            actions: Set(conditions.filter(\.1).map(\.0)),
            translationIds: SelectedTranslationsPreferences.shared.selectedTranslationIds
        )
    }

    /// `anchor`: in window coordinates; what the action presents opens there, kept on the pages.
    func runAyah(_ action: QuranHostAyahAction, anchor: CGRect?) {
        guard let verse = contentViewModel?.hostSelection, let pagesView = presenter?.pagesView else {
            return
        }
        let bounds = pagesView.bounds
        let rect = anchor.map { QuranView.popoverRect(for: pagesView.convert($0, from: nil), in: bounds) } ?? bounds
        let point = CGPoint(x: rect.midX, y: rect.midY)
        guard action != .menu else {
            presentAyahMenu(in: pagesView, at: point, verses: [verse])
            return
        }
        let input = ayahMenuInput(for: [verse], in: pagesView, at: point)
        let actions = deps.ayahMenuBuilder.actions(withListener: self, input: input)
        switch action {
        case .play: actions.play()
        case .tag: actions.tag()
        case .translation: actions.showTranslation()
        case .copy: Task { await actions.copy() }
        case .shareText: Task { await actions.shareText() }
        case .shareImage: Task { await actions.shareImage() }
        case .menu: break
        }
    }

    func loadAyahText(_ verse: AyahNumber) async -> QuranHostAyahText {
        // Before the load, after which another ayah may be selected.
        let canShareText = selectionActions(for: verse).canShareText
        var study: ShareableVerseStudy?
        do {
            study = try await deps.studyText?.studyText(for: verse)
        } catch {
            crasher.recordError(error, reason: "Failed to retrieve verse text for the host")
        }
        return .make(for: verse, study: study, showsArabic: canShareText)
    }

    // MARK: Private

    /// For what the menu would offer only; running an action builds its own, with where to present from.
    private func selectionActions(for verse: AyahNumber) -> AyahMenuActions {
        if let cached = hostLink?.selectionActions, cached.verse == verse, cached.mode == quranMode {
            return cached.actions
        }
        let input = ayahMenuInput(for: [verse], in: UIView(), at: .zero)
        let actions = deps.ayahMenuBuilder.actions(withListener: self, input: input)
        hostLink?.selectionActions = (verse, quranMode, actions)
        return actions
    }
}
