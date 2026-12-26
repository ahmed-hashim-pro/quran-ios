//
//  VerseOverlays.swift
//  Quran
//
//  Created by Mohamed Afifi on 4/2/17.
//

import QuranKit

public struct VerseOverlays: Equatable {
    // MARK: Lifecycle

    public init() { }

    // MARK: Public

    public var playingVerses: [AyahNumber] = []
    public var selectedVerses: [AyahNumber] = []
    /// The verse content scrolls to after navigation; content clears it once it has scrolled there.
    public var navigationTarget: AyahNumber?
    /// The verse briefly painted after navigation. Visual only; it never requests scrolling.
    public var navigationHighlight: AyahNumber?
    public var colorHighlights: [AyahNumber: HighlightColor] = [:]
    public var notedVerses: Set<AyahNumber> = []
    #if QURAN_SYNC
    public var collectionVerses: Set<AyahNumber> = []
    public var readingBookmarks: [PlacedReadingBookmark] = []
    #endif

    public var pointedWord: Word?

    /// My Stream's Learn with the teacher: the ayahs of the piece being learned, drawn as a selection. It never scrolls
    /// or turns the page; the lesson shows the piece itself.
    public var lessonPiece: [AyahNumber] = []

    /// My Stream's voice follow: the ayah being recited, drawn as playback's is. It never scrolls or turns the
    /// page; voice follow turns pages itself.
    public var recitingVerse: AyahNumber?
    /// And with Mark each word on, the word inside it.
    public var recitedWord: Word?
    /// And checking a recitation, its marks and the words hidden ahead.
    public var voiceCheck: VoiceCheckOverlay?

    /// My Stream's Mac reader: the ayah the host has selected, drawn as a selection. It never scrolls.
    public var hostSelection: AyahNumber? = nil
}

extension VerseOverlays {
    /// Filters overlays for rendering one page.
    public func restricted(to page: Page) -> Self {
        var overlays = self
        overlays.playingVerses = playingVerses.filter { $0.page == page }
        overlays.selectedVerses = selectedVerses.filter { $0.page == page }
        overlays.navigationTarget = navigationTarget.flatMap { $0.page == page ? $0 : nil }
        overlays.navigationHighlight = navigationHighlight.flatMap { $0.page == page ? $0 : nil }
        overlays.colorHighlights = colorHighlights.filter { $0.key.page == page }
        overlays.notedVerses = notedVerses.filter { $0.page == page }
        overlays.lessonPiece = lessonPiece.filter { $0.page == page }
        overlays.pointedWord = pointedWord.flatMap { $0.verse.page == page ? $0 : nil }
        overlays.recitingVerse = recitingVerse.flatMap { $0.page == page ? $0 : nil }
        overlays.recitedWord = recitedWord.flatMap { $0.verse.page == page ? $0 : nil }
        overlays.voiceCheck = voiceCheck?.restricted(to: page)
        // A split ayah opens at the foot of the page before its own, and only a page's first ayah can be one.
        overlays.hostSelection = hostSelection.flatMap {
            $0.page == page || ($0 == $0.page.firstVerse && $0.page.previous == page) ? $0 : nil
        }
        #if QURAN_SYNC
        overlays.collectionVerses = collectionVerses.filter { $0.page == page }
        overlays.readingBookmarks = readingBookmarks.filter { bookmark in
            switch bookmark.placement {
            case .ayah(let ayah): ayah.page == page
            case .page(let bookmarkedPage): bookmarkedPage == page
            }
        }
        #endif
        return overlays
    }

    #if QURAN_SYNC
    /// Every indicator on `verse`, which the translation view shows.
    public func indicators(for verse: AyahNumber) -> Set<AyahIndicator> {
        var indicators: Set<AyahIndicator> = []
        if notedVerses.contains(verse) {
            indicators.insert(.note)
        }
        if collectionVerses.contains(verse) {
            indicators.insert(.collection)
        }
        for bookmark in readingBookmarks where bookmark.isAt(verse) {
            indicators.insert(.readingBookmark(bookmark.slot))
        }
        return indicators
    }

    /// The reading bookmark slots on each bookmarked ayah, in `ReadingBookmarkSlot.allCases` order.
    public var readingBookmarkSlotsByVerse: [AyahNumber: [ReadingBookmarkSlot]] {
        var slotsByVerse: [AyahNumber: [ReadingBookmarkSlot]] = [:]
        for bookmark in readingBookmarks {
            if case .ayah(let ayah) = bookmark.placement {
                slotsByVerse[ayah, default: []].append(bookmark.slot)
            }
        }
        return slotsByVerse.mapValues(Self.ordered)
    }

    /// The reading bookmark slots placed on `page` itself, in `ReadingBookmarkSlot.allCases` order.
    public func pageReadingBookmarkSlots(on page: Page) -> [ReadingBookmarkSlot] {
        Self.ordered(readingBookmarks.compactMap { bookmark in
            bookmark.placement == .page(page) ? bookmark.slot : nil
        })
    }

    private static func ordered(_ slots: [ReadingBookmarkSlot]) -> [ReadingBookmarkSlot] {
        ReadingBookmarkSlot.allCases.filter(slots.contains)
    }
    #endif

    public func needsScrolling(comparingTo oldValue: Self) -> Bool {
        if oldValue.playingVerses != playingVerses {
            return true
        }
        // Only a new target scrolls; clearing a consumed target must not.
        if navigationTarget != nil, oldValue.navigationTarget != navigationTarget {
            return true
        }
        return false
    }

    public func firstScrollingVerse() -> AyahNumber? {
        if let firstPlayingVerse = playingVerses.first {
            return firstPlayingVerse
        }
        return navigationTarget
    }

    public func verseToScrollTo(comparingTo oldValue: Self) -> AyahNumber? {
        func verseToScrollToIfChanged(_ keyPath: KeyPath<Self, [AyahNumber]>) -> AyahNumber? {
            let ayahToScrollTo = self[keyPath: keyPath].last
            if self[keyPath: keyPath] != oldValue[keyPath: keyPath] {
                if let ayah = ayahToScrollTo {
                    return ayah
                }
            }
            return nil
        }

        return verseToScrollToIfChanged(\.selectedVerses) ?? verseToScrollToIfChanged(\.playingVerses)
    }
}
