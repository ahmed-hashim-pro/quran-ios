import QuranKit
import XCTest
@testable import QuranAnnotations

final class VerseOverlaysTests: XCTestCase {
    func test_restricted_keepsOnlyThePagesVersesAndPreservesTheirOrder() {
        let page = Quran.hafsMadani1405.pages[0]
        let first = page.verses[0]
        let second = page.verses[1]
        let other = Quran.hafsMadani1405.pages[1].firstVerse
        var overlays = VerseOverlays()
        overlays.playingVerses = [second, other, first]
        overlays.selectedVerses = [other, first, second]
        overlays.navigationTarget = first
        overlays.navigationHighlight = second
        overlays.colorHighlights = [first: .green, other: .blue]
        overlays.notedVerses = [second, other]
        overlays.pointedWord = Word(verse: second, wordNumber: 1)

        let restricted = overlays.restricted(to: page)

        XCTAssertEqual(restricted.playingVerses, [second, first])
        XCTAssertEqual(restricted.selectedVerses, [first, second])
        XCTAssertEqual(restricted.navigationTarget, first)
        XCTAssertEqual(restricted.navigationHighlight, second)
        XCTAssertEqual(restricted.colorHighlights, [first: .green])
        XCTAssertEqual(restricted.notedVerses, [second])
        XCTAssertEqual(restricted.pointedWord, overlays.pointedWord)
        XCTAssertEqual(overlays.playingVerses, [second, other, first])
    }

    func test_restricted_removesNavigationTargetAndPointedWordFromAnotherPage() {
        let page = Quran.hafsMadani1405.pages[0]
        let other = Quran.hafsMadani1405.pages[1].firstVerse
        var overlays = VerseOverlays()
        overlays.navigationTarget = other
        overlays.navigationHighlight = other
        overlays.pointedWord = Word(verse: other, wordNumber: 1)

        let restricted = overlays.restricted(to: page)

        XCTAssertNil(restricted.navigationTarget)
        XCTAssertNil(restricted.navigationHighlight)
        XCTAssertNil(restricted.pointedWord)
    }

    func test_scrollingTarget_prefersPlayingVerseOverNavigation() {
        let verses = Quran.hafsMadani1405.pages[0].verses
        var overlays = VerseOverlays()
        overlays.playingVerses = [verses[0], verses[1]]
        overlays.navigationTarget = verses[2]

        XCTAssertEqual(overlays.firstScrollingVerse(), verses[0])

        overlays.playingVerses = []

        XCTAssertEqual(overlays.firstScrollingVerse(), verses[2])
    }

    func test_needsScrolling_onlyForANewNavigationTarget() {
        let verses = Quran.hafsMadani1405.pages[0].verses
        let original = VerseOverlays()
        var targeted = original
        targeted.navigationTarget = verses[0]
        var retargeted = targeted
        retargeted.navigationTarget = verses[1]
        var consumed = retargeted
        consumed.navigationTarget = nil

        XCTAssertTrue(targeted.needsScrolling(comparingTo: original))
        XCTAssertTrue(retargeted.needsScrolling(comparingTo: targeted))
        XCTAssertFalse(consumed.needsScrolling(comparingTo: retargeted))
    }

    func test_needsScrolling_ignoresTheNavigationHighlight() {
        let original = VerseOverlays()
        var highlighted = original
        highlighted.navigationHighlight = Quran.hafsMadani1405.firstVerse

        XCTAssertFalse(highlighted.needsScrolling(comparingTo: original))
        XCTAssertFalse(original.needsScrolling(comparingTo: highlighted))
    }

    func test_pageNavigation_prefersLastSelectedVerseOverLastPlayingVerse() {
        let verses = Quran.hafsMadani1405.pages[0].verses
        let original = VerseOverlays()
        var updated = original
        updated.playingVerses = [verses[0], verses[1]]
        updated.selectedVerses = [verses[2], verses[3]]

        XCTAssertEqual(updated.verseToScrollTo(comparingTo: original), verses[3])
    }
}

final class VerseOverlaysRecitationTests: XCTestCase {
    func test_restricted_keepsTheRecitingVerseAndWordOnTheirPageOnly() {
        let page = Quran.hafsMadani1405.pages[0]
        let verse = page.verses[1]
        var overlays = VerseOverlays()
        overlays.recitingVerse = verse
        overlays.recitedWord = Word(verse: verse, wordNumber: 2)

        let restricted = overlays.restricted(to: page)
        let elsewhere = overlays.restricted(to: Quran.hafsMadani1405.pages[1])

        XCTAssertEqual(restricted.recitingVerse, verse)
        XCTAssertEqual(restricted.recitedWord, overlays.recitedWord)
        XCTAssertNil(elsewhere.recitingVerse)
        XCTAssertNil(elsewhere.recitedWord)
    }

    func test_theRecitingVerseNeverScrolls() {
        let verses = Quran.hafsMadani1405.pages[3].verses
        let before = VerseOverlays()
        var after = before
        after.recitingVerse = verses[0]

        XCTAssertFalse(after.needsScrolling(comparingTo: before))
        XCTAssertNil(after.verseToScrollTo(comparingTo: before))
        XCTAssertNil(after.firstScrollingVerse())
    }

    func test_restricted_keepsTheHostSelectionOnItsPageOnly() {
        let page = Quran.hafsMadani1405.pages[0]
        let verse = page.verses[1]
        var overlays = VerseOverlays()
        overlays.hostSelection = verse

        XCTAssertEqual(overlays.restricted(to: page).hostSelection, verse)
        XCTAssertNil(overlays.restricted(to: Quran.hafsMadani1405.pages[1]).hostSelection)
    }

    func test_restricted_keepsAHostSelectionThatOpensItsPageOnThePageBeforeToo() {
        let pages = Quran.hafsShemerly.pages
        let split = AyahNumber(quran: .hafsShemerly, sura: 2, ayah: 16)!
        XCTAssertEqual(split, pages[3].firstVerse)
        var overlays = VerseOverlays()
        overlays.hostSelection = split

        XCTAssertEqual(overlays.restricted(to: pages[2]).hostSelection, split)
        XCTAssertEqual(overlays.restricted(to: pages[3]).hostSelection, split)
        XCTAssertNil(overlays.restricted(to: pages[1]).hostSelection)
        XCTAssertNil(overlays.restricted(to: pages[4]).hostSelection)
    }

    func test_restricted_aHostSelectionInsideItsPageStaysOnItsPage() {
        let pages = Quran.hafsShemerly.pages
        let second = pages[3].verses[1]
        var overlays = VerseOverlays()
        overlays.hostSelection = second

        XCTAssertEqual(overlays.restricted(to: pages[3]).hostSelection, second)
        XCTAssertNil(overlays.restricted(to: pages[2]).hostSelection)
    }

    func test_restricted_otherOverlaysOfAPageOpenerStayOnTheirPage() {
        let pages = Quran.hafsShemerly.pages
        let split = pages[3].firstVerse
        var overlays = VerseOverlays()
        overlays.selectedVerses = [split]
        overlays.playingVerses = [split]
        overlays.recitingVerse = split

        let before = overlays.restricted(to: pages[2])

        XCTAssertEqual(before.selectedVerses, [])
        XCTAssertEqual(before.playingVerses, [])
        XCTAssertNil(before.recitingVerse)
    }

    func test_hostSelection_neverAsksToScroll() {
        let verses = Quran.hafsMadani1405.pages[3].verses
        var before = VerseOverlays()
        before.playingVerses = [verses[1]]
        before.selectedVerses = [verses[2]]
        var after = before
        after.hostSelection = verses[0]

        XCTAssertNotEqual(after, before)
        XCTAssertFalse(after.needsScrolling(comparingTo: before))
        XCTAssertNil(after.verseToScrollTo(comparingTo: before))

        var alone = VerseOverlays()
        alone.hostSelection = verses[0]
        XCTAssertNil(alone.firstScrollingVerse())
    }

    func test_voiceCheck_keepsThePagesMarksAndHidesWhatComesAfterItsFirstHiddenWord() {
        let pages = Quran.hafsMadani1405.pages
        let here = pages[1].verses[1]
        let before = pages[0].firstVerse
        let after = pages[2].firstVerse
        var overlays = VerseOverlays()
        overlays.voiceCheck = VoiceCheckOverlay(
            marks: [Word(verse: before, wordNumber: 1), Word(verse: here, wordNumber: 2)],
            tajweedMarks: [Word(verse: here, wordNumber: 3)],
            hideFrom: Word(verse: here, wordNumber: 4),
            peek: Word(verse: after, wordNumber: 1)
        )

        let earlier = overlays.restricted(to: pages[0]).voiceCheck
        XCTAssertEqual(earlier?.marks, [Word(verse: before, wordNumber: 1)])
        XCTAssertNil(earlier?.hideFrom)

        let page = overlays.restricted(to: pages[1]).voiceCheck
        XCTAssertEqual(page?.marks, [Word(verse: here, wordNumber: 2)])
        XCTAssertEqual(page?.tajweedMarks, [Word(verse: here, wordNumber: 3)])
        XCTAssertEqual(page?.hides(Word(verse: here, wordNumber: 3)), false)
        XCTAssertEqual(page?.hides(Word(verse: here, wordNumber: 4)), true)
        XCTAssertNil(page?.peek)

        // a later page is hidden whole, the same however the place moves on before it
        let later = overlays.restricted(to: pages[2]).voiceCheck
        XCTAssertEqual(later?.hides(Word(verse: after, wordNumber: 1)), true)
        XCTAssertEqual(later?.peek, Word(verse: after, wordNumber: 1))
        overlays.voiceCheck?.hideFrom = Word(verse: here, wordNumber: 5)
        XCTAssertEqual(overlays.restricted(to: pages[2]).voiceCheck, later)
    }

    func test_voiceCheck_aWordWithoutItsOwnBoxHidesFromTheNextAyah() {
        let verses = Quran.hafsMadani1405.pages[1].verses
        let check = VoiceCheckOverlay(hideFrom: Word(verse: verses[0], wordNumber: Int.max))
        XCTAssertFalse(check.hides(Word(verse: verses[0], wordNumber: 9)))
        XCTAssertTrue(check.hides(Word(verse: verses[1], wordNumber: 1)))
    }

    func test_voiceCheck_hideToLimitsTheHidingToThePiece() {
        let verses = Quran.hafsMadani1405.pages[1].verses
        let last = verses[2]
        let limit = last.sura.suraNumber * 1000 + last.ayah
        let check = VoiceCheckOverlay(hideFrom: Word(verse: verses[0], wordNumber: 2), hideTo: limit)

        XCTAssertTrue(check.hides(Word(verse: verses[2], wordNumber: 3)))
        XCTAssertFalse(check.hides(Word(verse: verses[3], wordNumber: 1)))
        XCTAssertFalse(check.hides(Word(verse: verses[0], wordNumber: 1)))
        XCTAssertTrue(VoiceCheckOverlay(hideFrom: check.hideFrom).hides(Word(verse: verses[3], wordNumber: 1)), "No limit by default")
    }

    func test_voiceCheck_restrictedToAPage_keepsHideTo() {
        let pages = Quran.hafsMadani1405.pages
        var overlays = VerseOverlays()
        overlays.voiceCheck = VoiceCheckOverlay(hideFrom: Word(verse: pages[1].verses[0], wordNumber: 1), hideTo: 2005)

        XCTAssertEqual(overlays.restricted(to: pages[1]).voiceCheck?.hideTo, 2005)
        XCTAssertEqual(overlays.restricted(to: pages[2]).voiceCheck?.hideTo, 2005)
    }
}
