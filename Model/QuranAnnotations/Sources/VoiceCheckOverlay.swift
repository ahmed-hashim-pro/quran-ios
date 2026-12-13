//
//  VoiceCheckOverlay.swift
//  QuranEngine
//

import QuranKit

/// My Stream's voice follow checking a recitation: a mark on each word not heard clearly, a mark of another colour on
/// each word with a tajweed remark, and the words ahead hidden until they are recited.
public struct VoiceCheckOverlay: Equatable {
    // MARK: Lifecycle

    public init(marks: Set<Word> = [], tajweedMarks: Set<Word> = [], hideFrom: Word? = nil, peek: Word? = nil, hideTo: Int = 0) {
        self.marks = marks
        self.tajweedMarks = tajweedMarks
        self.hideFrom = hideFrom
        self.peek = peek
        self.hideTo = hideTo
    }

    // MARK: Public

    public var marks: Set<Word>
    public var tajweedMarks: Set<Word>
    /// That word and every word after it are hidden. A `wordNumber` of `Int.max`, for a word whose box the print
    /// lacks, hides from the next ayah.
    public var hideFrom: Word?
    /// A word on the hidden line being pressed: that line shows until the finger lifts.
    public var peek: Word?

    /// With `hideFrom`, the last ayah that may be hidden, as sura * 1000 + ayah; 0 for no limit. A lesson hides its
    /// own piece and no more.
    public var hideTo: Int

    public func hides(_ word: Word) -> Bool {
        if hideTo > 0, word.verse.sura.suraNumber * 1000 + word.verse.ayah > hideTo {
            return false
        }
        return hideFrom.map { word >= $0 } ?? false
    }

    /// The overlay for drawing one page.
    public func restricted(to page: Page) -> Self {
        var overlay = self
        overlay.marks = marks.filter { $0.verse.page == page }
        overlay.tajweedMarks = tajweedMarks.filter { $0.verse.page == page }
        // a page wholly hidden, or not at all, stays the same while the place moves on elsewhere
        // Page numbers, not Page's own < and >: those come from QuranKit's internal QuranValueGroup, which a
        // Release build does not export to other modules, so comparing Pages here fails to link.
        overlay.hideFrom = hideFrom.flatMap { from in
            let fromPage = from.verse.page.pageNumber
            if fromPage > page.pageNumber {
                return nil
            }
            return fromPage < page.pageNumber ? Word(verse: page.firstVerse, wordNumber: 0) : from
        }
        overlay.peek = peek.flatMap { $0.verse.page == page ? $0 : nil }
        return overlay
    }
}
