//
//  QuranBuilder.swift
//  Quran
//
//  Created by Afifi, Mohamed on 3/31/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import AnnotationsService
import AppDependencies
import AudioBannerFeature
import AudioDownloadsFeature
import AyahMenuFeature
#if QURAN_SYNC
import BookmarksFeature
#endif
import MoreMenuFeature
import NoteEditorFeature
#if QURAN_SYNC
import NotesFeature
#endif
import QuranContentFeature
import QuranKit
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
import WordPointerFeature

/// Tags `ayah` in the app's own bookmark tags, presenting from `presenter`.
public typealias QuranAyahTagger = @MainActor (_ ayah: AyahNumber, _ presenter: UIViewController) -> Void

/// Shares `card` as an image, presenting from `presenter`, as My Stream's Android does from its ayah menu.
public typealias QuranAyahCardSharer = @MainActor (_ card: ShareableVerseCard, _ presenter: UIViewController) -> Void

/// Shows the tafsir of `ayah` over the reader, presenting from `presenter`. `showAyah` turns the page to an ayah and marks
/// it; `closed` ends the mark.
public typealias QuranTafsirPresenter = @MainActor (
    _ ayah: AyahNumber, _ presenter: UIViewController,
    _ showAyah: @escaping (AyahNumber) -> Void, _ closed: @escaping () -> Void
) -> Void

/// Lets the user pick another print, presenting from `presenter`; `page` is the one being read.
public typealias QuranPrintChooser = @MainActor (_ page: Page, _ presenter: UIViewController) -> Void

/// Opens one of the app's own screens from `presenter`, such as quran_android's Advanced Options (the import
/// and export of bookmarks) or its Help.
public typealias QuranAdvancedOptionsOpener = @MainActor (_ presenter: UIViewController) -> Void

/// The reader `QuranBuilder` builds, turned to a page or an ayah while it is open, as quran_android opens a
/// link's target. It closes whatever it presents first, and highlights an ayah as it does one it opens on.
@MainActor
public protocol QuranReaderNavigating: AnyObject {
    func navigate(to page: Page)
    func navigate(to ayah: AyahNumber)
    /// With `selecting` false, a selecting host gets no selection, as when the ayah only marks a place.
    func navigate(to ayah: AyahNumber, selecting: Bool)
}

@MainActor
public struct QuranBuilder {
    // MARK: Lifecycle

    /// The ayah menu offers quran_android's Tag only when `tagAyah` is given and Share as image only when
    /// `shareCard` is, Tafsir only when `showTafsir` is, the More menu a print choice only when `choosePrint` is, the reader's settings Advanced
    /// Options only when `openAdvancedOptions` is, and the More menu Help only when `openHelp` is. Voice follow's
    /// ways in show only when `voiceFollow` is given, and Memorise runs over the reader only when `memorise` is, and Learn with the teacher
    /// has its ways in only when `teach` is. A host that draws the reader's bars itself gives `hostChrome`.
    public init(
        container: AppDependencies,
        tagAyah: QuranAyahTagger? = nil,
        shareCard: QuranAyahCardSharer? = nil,
        showTafsir: QuranTafsirPresenter? = nil,
        choosePrint: QuranPrintChooser? = nil,
        openAdvancedOptions: QuranAdvancedOptionsOpener? = nil,
        openHelp: QuranAdvancedOptionsOpener? = nil,
        voiceFollow: QuranVoiceFollow? = nil,
        memorise: QuranMemorise? = nil,
        teach: QuranTeach? = nil,
        hostChrome: QuranHostChrome? = nil
    ) {
        self.container = container
        self.tagAyah = tagAyah
        self.shareCard = shareCard
        self.showTafsir = showTafsir
        self.choosePrint = choosePrint
        self.openAdvancedOptions = openAdvancedOptions
        self.openHelp = openHelp
        self.voiceFollow = voiceFollow
        self.memorise = memorise
        self.teach = teach
        self.hostChrome = hostChrome
    }

    // MARK: Public

    /// This builder, for a reader whose bars `hostChrome`'s host draws.
    public func hosting(_ hostChrome: QuranHostChrome) -> QuranBuilder {
        var builder = self
        builder.hostChrome = hostChrome
        builder.studyText = ShareableVerseTextRetriever(
            databasesURL: container.databasesURL,
            quranFileURL: container.quranUthmaniV2Database
        )
        return builder
    }

    public func build(input: QuranInput) -> UIViewController {
        let overlayService = VerseOverlayService()

        let reading = ReadingPreferences.shared.reading
        let quran = reading.quran
        #if QURAN_SYNC
        let noteService = container.mobileSyncNoteService()
        let annotationsObserver = QuranAnnotationsObserver(
            noteService: noteService,
            highlightService: container.ayahHighlightService(),
            collectionService: container.ayahBookmarkCollectionService(),
            readingBookmarkService: container.readingBookmarkService(),
            quran: quran,
            overlayService: overlayService
        )
        var interactorDeps = QuranInteractor.Deps(
            quran: quran,
            overlayService: overlayService,
            ayahMenuBuilder: AyahMenuBuilder(container: container),
            moreMenuBuilder: MoreMenuBuilder(),
            audioBannerBuilder: AudioBannerBuilder(container: container),
            wordPointerBuilder: WordPointerBuilder(container: container),
            contentBuilder: ContentBuilder(container: container, overlayService: overlayService),
            translationsSelectionBuilder: TranslationsListBuilder(container: container),
            translationVerseBuilder: TranslationVerseBuilder(container: container),
            resources: container.readingResources,
            annotationsObserver: annotationsObserver,
            ayahNotesBuilder: AyahNotesBuilder(container: container),
            bookmarkAyahsBuilder: BookmarkAyahsBuilder(container: container),
            noteService: noteService,
            readingBookmarkMenuBuilder: ReadingBookmarkMenuBuilder(container: container)
        )
        #else
        let pageBookmarkService = PageBookmarkService(persistence: container.pageBookmarkPersistence)
        let noteService = container.noteService()
        let annotationsObserver = QuranAnnotationsObserver(
            noteService: noteService,
            quran: quran,
            overlayService: overlayService
        )
        var interactorDeps = QuranInteractor.Deps(
            quran: quran,
            overlayService: overlayService,
            ayahMenuBuilder: AyahMenuBuilder(container: container),
            moreMenuBuilder: MoreMenuBuilder(),
            audioBannerBuilder: AudioBannerBuilder(container: container),
            wordPointerBuilder: WordPointerBuilder(container: container),
            contentBuilder: ContentBuilder(container: container, overlayService: overlayService),
            translationsSelectionBuilder: TranslationsListBuilder(container: container),
            translationVerseBuilder: TranslationVerseBuilder(container: container),
            resources: container.readingResources,
            annotationsObserver: annotationsObserver,
            noteEditorBuilder: NoteEditorBuilder(container: container),
            analytics: container.analytics,
            pageBookmarkService: pageBookmarkService,
            noteService: noteService
        )
        #endif
        interactorDeps.tagAyah = tagAyah
        interactorDeps.shareCard = shareCard
        interactorDeps.showTafsir = showTafsir
        interactorDeps.choosePrint = choosePrint
        interactorDeps.openAdvancedOptions = openAdvancedOptions
        interactorDeps.openHelp = openHelp
        interactorDeps.voiceFollow = voiceFollow
        interactorDeps.memorise = memorise
        interactorDeps.teach = teach
        interactorDeps.hostChrome = hostChrome
        interactorDeps.studyText = studyText
        interactorDeps.audioDownloadsBuilder = AudioDownloadsBuilder(container: container)
        interactorDeps.searchBuilder = SearchBuilder(container: container)
        interactorDeps.localTranslationsRetriever = LocalTranslationsRetriever(databasesURL: container.databasesURL)
        let interactor = QuranInteractor(deps: interactorDeps, input: input)
        let viewController = QuranViewController(interactor: interactor)
        return viewController
    }

    // MARK: Internal

    let container: AppDependencies
    let tagAyah: QuranAyahTagger?
    let shareCard: QuranAyahCardSharer?
    let showTafsir: QuranTafsirPresenter?
    let choosePrint: QuranPrintChooser?
    let openAdvancedOptions: QuranAdvancedOptionsOpener?
    let openHelp: QuranAdvancedOptionsOpener?
    let voiceFollow: QuranVoiceFollow?
    let memorise: QuranMemorise?
    let teach: QuranTeach?
    private(set) var hostChrome: QuranHostChrome?
    private(set) var studyText: ShareableVerseTextRetriever?
}
