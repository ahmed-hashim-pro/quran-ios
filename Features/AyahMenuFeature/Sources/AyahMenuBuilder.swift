//
//  AyahMenuBuilder.swift
//  Quran
//
//  Created by Afifi, Mohamed on 4/11/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import AnnotationsService
import AppDependencies
import QuranAnnotations
import QuranKit
import QuranTextKit
import UIKit

public struct AyahMenuInput {
    // MARK: Lifecycle

    #if QURAN_SYNC
    public init(
        sourceView: UIView,
        pointInView: CGPoint,
        verses: [AyahNumber],
        notes: [QuranAnnotations.Note],
        highlightVerses: [AyahNumber: HighlightColor] = [:],
        bookmarkedVerses: Set<AyahNumber> = [],
        readingBookmark: PlacedReadingBookmark? = nil
    ) {
        self.sourceView = sourceView
        self.pointInView = pointInView
        self.verses = verses
        self.notes = notes
        self.highlightVerses = highlightVerses
        self.bookmarkedVerses = bookmarkedVerses
        self.readingBookmark = readingBookmark
    }
    #else
    public init(
        sourceView: UIView,
        pointInView: CGPoint,
        verses: [AyahNumber],
        notes: [QuranAnnotations.Note]
    ) {
        self.sourceView = sourceView
        self.pointInView = pointInView
        self.verses = verses
        self.notes = notes
    }
    #endif

    // MARK: Public

    /// Shows quran_android's Tag row, which the listener answers in `tagVerses(_:)`.
    public var canTag = false
    /// Shows My Stream's Tafsir, which the listener answers in `showTafsir(_:)`.
    public var canShowTafsir = false
    /// Copy and Share read the Hafs text, so quran_android hides them on Warsh and Qaloon pages.
    public var canShareText = true
    /// Shows My Stream's Share as image, which the listener answers in `shareCard(_:)`. It reads the same Hafs text,
    /// so it hides with Copy and Share.
    public var canShareCard = false
    /// Shows My Stream's Follow my recitation from here, which the listener answers in `reciteFromHere(_:)`.
    public var canRecite = false
    /// Shows My Stream's Learn from here, which the listener answers in `learnFromHere(_:)`.
    public var canLearn = false

    // MARK: Internal

    let sourceView: UIView
    let pointInView: CGPoint
    let verses: [AyahNumber]
    let notes: [QuranAnnotations.Note]
    #if QURAN_SYNC
    let highlightVerses: [AyahNumber: HighlightColor]
    let bookmarkedVerses: Set<AyahNumber>
    let readingBookmark: PlacedReadingBookmark?
    #endif
}

@MainActor
public struct AyahMenuBuilder {
    // MARK: Lifecycle

    public init(container: AppDependencies) {
        self.container = container
    }

    // MARK: Public

    public func build(withListener listener: AyahMenuListener, input: AyahMenuInput) -> UIViewController {
        AyahMenuViewController(viewModel: viewModel(listener: listener, input: input))
    }

    public func actions(withListener listener: AyahMenuListener, input: AyahMenuInput) -> AyahMenuActions {
        AyahMenuActions(viewModel: viewModel(listener: listener, input: input))
    }

    // MARK: Private

    private let container: AppDependencies

    private func viewModel(listener: AyahMenuListener, input: AyahMenuInput) -> AyahMenuViewModel {
        let textRetriever = ShareableVerseTextRetriever(
            databasesURL: container.databasesURL,
            quranFileURL: container.quranUthmaniV2Database
        )
        #if QURAN_SYNC
        let deps = AyahMenuViewModel.Deps(
            sourceView: input.sourceView,
            pointInView: input.pointInView,
            verses: input.verses,
            textRetriever: textRetriever,
            notes: input.notes,
            highlightVerses: input.highlightVerses,
            bookmarkedVerses: input.bookmarkedVerses,
            readingBookmark: input.readingBookmark,
            canTag: input.canTag,
            canShowTafsir: input.canShowTafsir,
            canShareText: input.canShareText,
            canShareCard: input.canShareCard,
            canRecite: input.canRecite,
            canLearn: input.canLearn,
            shareLink: input.canShareText ? input.verses.first.flatMap { container.ayahShareLink(for: $0) } : nil
        )
        #else
        let deps = AyahMenuViewModel.Deps(
            sourceView: input.sourceView,
            pointInView: input.pointInView,
            verses: input.verses,
            textRetriever: textRetriever,
            notes: input.notes,
            noteService: container.noteService(),
            canTag: input.canTag,
            canShowTafsir: input.canShowTafsir,
            canShareText: input.canShareText,
            canShareCard: input.canShareCard,
            canRecite: input.canRecite,
            canLearn: input.canLearn,
            shareLink: input.canShareText ? input.verses.first.flatMap { container.ayahShareLink(for: $0) } : nil
        )
        #endif
        let viewModel = AyahMenuViewModel(deps: deps)
        viewModel.listener = listener
        return viewModel
    }
}
