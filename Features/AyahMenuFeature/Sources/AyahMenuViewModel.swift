//
//  AyahMenuViewModel.swift
//  Quran
//
//  Created by Afifi, Mohamed on 4/11/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import AnnotationsService
import AppDependencies
import Crashing
import Localization
import NoorUI
import QuranAnnotations
import QuranAudioKit
import QuranKit
import QuranLocalization
import QuranTextKit
import ReadingService
import UIKit
import Utilities
import VLogging

@MainActor
public protocol AyahMenuListener: AnyObject {
    func dismissAyahMenu()

    func playAudio(_ from: AyahNumber, to: AyahNumber?, repeatVerses: Bool)

    func shareText(_ lines: [String], in sourceView: UIView, at point: CGPoint)
    /// Dismisses the ayah menu and presents `error` to the user.
    func showError(_ error: Error)
    func showTranslation(_ verses: [AyahNumber])
    #if QURAN_SYNC
    func showNotes(for verses: [AyahNumber], addingNewNote: Bool) async
    #else
    func showNoteEditor(for verses: [AyahNumber]) async
    #endif
    func deleteNotes(in verses: [AyahNumber]) async
    #if QURAN_SYNC
    func showCollectionEditor(for verses: [AyahNumber])
    func showReadingBookmarkMenu(for ayah: AyahNumber, in sourceView: UIView, at point: CGPoint)
    #endif
    func tagVerses(_ verses: [AyahNumber])
    func shareCard(_ card: ShareableVerseCard)
    func reciteFromHere(_ verses: [AyahNumber])
    func learnFromHere(_ verses: [AyahNumber])
    func showTafsir(_ verses: [AyahNumber])
}

extension AyahMenuListener {
    /// Only menus built with `AyahMenuInput.canTag` offer tagging.
    public func tagVerses(_ verses: [AyahNumber]) {}
    /// Only menus built with `AyahMenuInput.canShareCard` offer Share as image.
    public func shareCard(_ card: ShareableVerseCard) {}
    /// Only menus built with `AyahMenuInput.canRecite` offer it.
    public func reciteFromHere(_ verses: [AyahNumber]) {}
    /// Only menus built with `AyahMenuInput.canLearn` offer it.
    public func learnFromHere(_ verses: [AyahNumber]) {}
    /// Only menus built with `AyahMenuInput.canShowTafsir` offer it.
    public func showTafsir(_ verses: [AyahNumber]) {}
}

// MARK: - ViewModel

@MainActor
final class AyahMenuViewModel {
    struct Deps {
        let sourceView: UIView
        let pointInView: CGPoint
        let verses: [AyahNumber]
        let textRetriever: ShareableVerseTextRetriever
        let notes: [QuranAnnotations.Note]
        #if QURAN_SYNC
        let highlightVerses: [AyahNumber: HighlightColor]
        let bookmarkedVerses: Set<AyahNumber>
        let readingBookmark: PlacedReadingBookmark?
        #else
        let noteService: NoteService
        #endif
        var canTag = false
        var canShowTafsir = false
        var canShareText = true
        var canShareCard = false
        var canRecite = false
        var canLearn = false
        var shareLink: AyahShareLink?
        var pasteboard = UIPasteboard.general
        let quranContentStatePreferences = QuranContentStatePreferences.shared
    }

    // MARK: Lifecycle

    init(deps: Deps) {
        self.deps = deps
    }

    // MARK: Internal

    weak var listener: AyahMenuListener?

    var verses: [AyahNumber] { deps.verses }

    var selectedAyah: AyahNumber? {
        deps.verses.count == 1 ? deps.verses.first : nil
    }

    var isTranslationView: Bool {
        deps.quranContentStatePreferences.quranMode == .translation
    }

    var highlightingColor: HighlightColor {
        #if QURAN_SYNC
        return HighlightPreferences.shared.lastUsedHighlightColor
        #else
        return deps.noteService.color(from: deps.notes)
        #endif
    }

    var playSubtitle: String {
        if deps.verses.count > 1 { // multiple verses selected
            return l("ayah.menu.selected-verses")
        }
        switch audioPreferences.audioEnd {
        case .juz: return l("ayah.menu.play-end-juz")
        case .sura: return l("ayah.menu.play-end-surah")
        case .page: return l("ayah.menu.play-end-page")
        case .quran: return l("ayah.menu.play-end-quran")
        case .quarter: return l("ayah.menu.play-end-quarter")
        case .hizb: return l("ayah.menu.play-end-hizb")
        }
    }

    #if QURAN_SYNC
    var bookmarkTitle: String {
        lFormat("bookmarks.editor.title", deps.verses.count)
    }

    var notesTitle: String {
        lFormat("ayah.menu.notes-count", deps.notes.count)
    }

    var bookmarkState: AyahMenuUI.BookmarkState {
        let colors = deps.verses.compactMap { deps.highlightVerses[$0] }
        guard !colors.isEmpty else {
            let selectedVerses = Set(deps.verses)
            return selectedVerses.isDisjoint(with: deps.bookmarkedVerses) ? .unhighlighted : .bookmarked
        }
        guard colors.count == deps.verses.count, Set(colors).count == 1, let color = colors.first else {
            return .partiallyHighlighted
        }
        return .highlighted(color)
    }

    var readingBookmarkState: AyahMenuUI.ReadingBookmarkState {
        guard selectedAyah != nil else {
            return .disabled(message: l("ayah.menu.reading-bookmark.single-ayah-only"))
        }
        return .available(bookmark: deps.readingBookmark)
    }
    #endif

    var repeatSubtitle: String {
        if deps.verses.count == 1 {
            return l("ayah.menu.selected-verse")
        }
        return l("ayah.menu.selected-verses")
    }

    var usesSyncedNotesIcon: Bool {
        #if QURAN_SYNC
        return true
        #else
        return false
        #endif
    }

    var noteState: AyahMenuUI.NoteState {
        #if QURAN_SYNC
        return deps.notes.isEmpty ? .noHighlight : .noted
        #else
        if deps.notes.isEmpty {
            return .noHighlight
        } else if containsText(deps.notes) {
            return .noted
        }
        return .highlighted
        #endif
    }

    // MARK: - Items & Actions

    func play() {
        logger.info("AyahMenu: play tapped. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.dismissAyahMenu()

        let verses = deps.verses
        let lastVerse = verses.count == 1 ? nil : verses.last
        listener?.playAudio(deps.verses[0], to: lastVerse, repeatVerses: false)
    }

    func repeatVerses() {
        logger.info("AyahMenu: repeat verses tapped. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.dismissAyahMenu()

        let verses = deps.verses
        listener?.playAudio(verses[0], to: verses.last, repeatVerses: true)
    }

    #if QURAN_SYNC
    func bookmark() {
        logger.info("AyahMenu: bookmark tapped. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.showCollectionEditor(for: deps.verses)
    }

    #else
    func updateHighlight(color: HighlightColor) async {
        logger.info("AyahMenu: update verse highlights. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.dismissAyahMenu()

        do {
            _ = try await deps.noteService.updateHighlight(
                verses: deps.verses,
                color: color,
                quran: ReadingPreferences.shared.reading.quran
            )
            logger.info("AyahMenu: notes updated")
        } catch {
            crasher.recordError(error, reason: "Failed to update highlights")
        }
    }
    #endif

    #if QURAN_SYNC
    func showReadingBookmarkMenu() {
        guard let ayah = selectedAyah else {
            return
        }
        logger.info("AyahMenu: show reading bookmark menu. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.showReadingBookmarkMenu(
            for: ayah,
            in: deps.sourceView,
            at: deps.pointInView
        )
    }
    #endif

    func deleteNotes() async {
        logger.info("AyahMenu: delete notes. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.dismissAyahMenu()
        await listener?.deleteNotes(in: deps.verses)
    }

    func editNote() async {
        #if QURAN_SYNC
        logger.info("AyahMenu: show notes. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        await listener?.showNotes(for: deps.verses, addingNewNote: deps.notes.isEmpty)
        #else
        logger.info("AyahMenu: edit notes. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        await listener?.showNoteEditor(for: deps.verses)
        #endif
    }

    var canTag: Bool { deps.canTag }
    var canShowTafsir: Bool { deps.canShowTafsir }
    var canShareText: Bool { deps.canShareText }
    var canShareLink: Bool { deps.shareLink != nil }
    var canShareCard: Bool { deps.canShareCard && deps.canShareText }
    var canRecite: Bool { deps.canRecite }
    var canLearn: Bool { deps.canLearn }

    func showTafsir() {
        logger.info("AyahMenu: tafsir. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.showTafsir(deps.verses)
    }

    func learnFromHere() {
        logger.info("AyahMenu: learn from here. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.learnFromHere(deps.verses)
    }

    func reciteFromHere() {
        logger.info("AyahMenu: recite from here. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.reciteFromHere(deps.verses)
    }

    func tag() {
        logger.info("AyahMenu: tag. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.tagVerses(deps.verses)
    }

    func showTranslation() {
        logger.info("AyahMenu: showTranslation. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        listener?.showTranslation(deps.verses)
    }

    func copy() async {
        logger.info("AyahMenu: copy. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        // Dismiss only after retrieval succeeds. On failure, `showError` dismisses the menu itself and
        // presents the alert once that dismissal finishes; an earlier dismissal would still be in flight.
        do {
            let lines = try await retrieveSelectedAyahText()
            listener?.dismissAyahMenu()
            deps.pasteboard.string = lines.joined(separator: "\n")
        } catch {
            if error.isCancelled {
                return
            }
            crasher.recordError(error, reason: "Failed to retrieve verse text for copy")
            listener?.showError(error)
        }
    }

    func share() async {
        logger.info("AyahMenu: share. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        do {
            let lines = try await retrieveSelectedAyahText()
            var withNewLines = lines.joined(separator: "\n")
            if let signature = deps.shareLink?.signature {
                withNewLines += "\n\n" + signature
            }
            listener?.shareText([withNewLines], in: deps.sourceView, at: deps.pointInView)
        } catch {
            if error.isCancelled {
                return
            }
            crasher.recordError(error, reason: "Failed to retrieve verse text for share")
            listener?.showError(error)
        }
    }

    /// My Stream's Share as image: the host draws the card from the verses' text, reference and shown translation.
    func shareCard() async {
        logger.info("AyahMenu: share card. Verses: \(deps.verses.map(\.nonLocalizedDescription).joined(separator: ", "))")
        do {
            let card = try await deps.textRetriever.cardForVerses(deps.verses)
            listener?.shareCard(card)
        } catch {
            if error.isCancelled {
                return
            }
            crasher.recordError(error, reason: "Failed to retrieve verse text for the share card")
            listener?.showError(error)
        }
    }

    /// quran_android's Share Ayah Link: "Surah name: ayah" over the link to the first selected ayah.
    func shareLink() {
        guard let link = deps.shareLink, let ayah = deps.verses.first else {
            return
        }
        logger.info("AyahMenu: share link. Verse: \(ayah.nonLocalizedDescription)")
        let label = lFormat("sura_ayah_sharing_str", table: .android, ayah.sura.localizedName(), ayah.ayah)
        listener?.shareText(["\(label)\n\(link.url.absoluteString)"], in: deps.sourceView, at: deps.pointInView)
    }

    // MARK: Private

    private let audioPreferences = AudioPreferences.shared

    private let deps: Deps

    // MARK: - Helper

    #if !QURAN_SYNC
    private func containsText(_ notes: [QuranAnnotations.Note]) -> Bool {
        notes.contains { note in
            !(note.text ?? "").isEmpty
        }
    }
    #endif

    private func retrieveSelectedAyahText() async throws -> [String] {
        try await deps.textRetriever.textForVerses(deps.verses)
    }
}
