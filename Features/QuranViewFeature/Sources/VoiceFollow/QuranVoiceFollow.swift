//
//  QuranVoiceFollow.swift
//  QuranEngine
//

import QuranKit
import UIKit

/// My Stream's voice follow, run by the host app: the reader shows its ways in (the mic on the reading bar,
/// Voice follow settings in the More menu and Follow my recitation from here on an ayah), tells it what the
/// reader does, and hands it a `QuranVoiceFollowReader` to drive the pages with.
public struct QuranVoiceFollow {
    // MARK: Lifecycle

    public init(
        isAvailable: @escaping @MainActor (Reading) -> Bool,
        isActive: @escaping @MainActor () -> Bool,
        attach: @escaping @MainActor (QuranVoiceFollowReader) -> Void,
        micTapped: @escaping @MainActor () -> Void,
        settingsTapped: @escaping @MainActor () -> Void,
        reciteFromHere: @escaping @MainActor (AyahNumber) -> Void,
        ayahPicked: @escaping @MainActor (AyahNumber) -> Void,
        pagesShown: @escaping @MainActor ([Page]) -> Void,
        pageTapped: @escaping @MainActor () -> Bool,
        backTapped: @escaping @MainActor () -> Bool,
        recitationStarted: @escaping @MainActor () -> Void,
        autoTurnStarted: @escaping @MainActor () -> Void,
        readerLeaving: @escaping @MainActor () -> Void
    ) {
        self.isAvailable = isAvailable
        self.isActive = isActive
        self.attach = attach
        self.micTapped = micTapped
        self.settingsTapped = settingsTapped
        self.reciteFromHere = reciteFromHere
        self.ayahPicked = ayahPicked
        self.pagesShown = pagesShown
        self.pageTapped = pageTapped
        self.backTapped = backTapped
        self.recitationStarted = recitationStarted
        self.autoTurnStarted = autoTurnStarted
        self.readerLeaving = readerLeaving
    }

    // MARK: Public

    /// Whether the ways in show for this print, in the Mushaf view; the translation view never shows them.
    public var isAvailable: @MainActor (Reading) -> Bool
    /// Voice follow is starting, listening or paused: the bars stay hidden.
    public var isActive: @MainActor () -> Bool
    /// The reader is ready, with its pages.
    public var attach: @MainActor (QuranVoiceFollowReader) -> Void
    public var micTapped: @MainActor () -> Void
    public var settingsTapped: @MainActor () -> Void
    public var reciteFromHere: @MainActor (AyahNumber) -> Void
    /// An ayah was long-pressed, which carries on from it while voice follow listens.
    public var ayahPicked: @MainActor (AyahNumber) -> Void
    /// Other pages are on screen, by voice follow's own turn or by hand.
    public var pagesShown: @MainActor ([Page]) -> Void
    /// A tap on the page; true when voice follow used it, to pause or carry on.
    public var pageTapped: @MainActor () -> Bool
    /// Back; true when voice follow used it, to stop and keep the reader open.
    public var backTapped: @MainActor () -> Bool
    public var recitationStarted: @MainActor () -> Void
    public var autoTurnStarted: @MainActor () -> Void
    /// Leaving the reader or switching to the translation view: voice follow stops quietly.
    public var readerLeaving: @MainActor () -> Void
}

/// What voice follow drives in the reader, handed to it by `QuranVoiceFollow.attach`.
@MainActor
public final class QuranVoiceFollowReader {
    // MARK: Lifecycle

    init(
        quran: Quran,
        reading: Reading,
        visiblePages: @escaping () -> [Page],
        show: @escaping (Page) -> Void,
        setBarsVisible: @escaping (Bool) -> Void,
        highlight: @escaping (AyahNumber?, Word?) -> Void,
        stopOtherPageTurners: @escaping () -> Void,
        presenter: @escaping () -> UIViewController?,
        setOverlay: @escaping (UIViewController) -> Void,
        showMessage: @escaping (String) -> Void,
        loadPageRows: @escaping () async -> [(page: Int, sura: Int, ayah: Int, glyphs: Int)]?
    ) {
        self.quran = quran
        self.reading = reading
        visiblePagesProvider = visiblePages
        self.show = show
        self.setBarsVisibleAction = setBarsVisible
        self.highlight = highlight
        stopOtherPageTurnersAction = stopOtherPageTurners
        presenterProvider = presenter
        setOverlayAction = setOverlay
        showMessageAction = showMessage
        self.loadPageRows = loadPageRows
    }

    // MARK: Public

    public let quran: Quran
    public let reading: Reading

    /// The pages on screen, one or two side by side, in order.
    public var visiblePages: [Page] {
        visiblePagesProvider().sorted()
    }

    /// Where a start with no ayah picked begins: the first ayah at the top of the page, where a reader starts
    /// reciting, not the surah that starts on it.
    public var startAyah: AyahNumber? {
        visiblePages.first?.firstVerse
    }

    /// The controller sheets and dialogs present from.
    public var presenter: UIViewController? {
        presenterProvider()
    }

    /// Shows page `number`; false past the last page of the print.
    @discardableResult
    public func showPage(_ number: Int) -> Bool {
        guard let page = Page(quran: quran, pageNumber: number) else {
            return false
        }
        if !visiblePages.contains(page) {
            show(page)
        }
        return true
    }

    public func setBarsVisible(_ visible: Bool) {
        setBarsVisibleAction(visible)
    }

    /// The ayah being recited, drawn as playback draws its ayah, and the word in it, or nil to clear them.
    public func highlightRecitation(ayah: AyahNumber?, word: Word?) {
        highlight(ayah, word)
    }

    /// Auto turn and any recitation stop, so voice follow alone turns the pages.
    public func stopOtherPageTurners() {
        stopOtherPageTurnersAction()
    }

    /// Lays `viewController` over the page, centred at its foot, above the content and under the bars. Taps on
    /// it do not reach the page.
    public func setOverlay(_ viewController: UIViewController) {
        setOverlayAction(viewController)
    }

    /// A short message at the page's foot, where the reader shows its own.
    public func showMessage(_ text: String) {
        showMessageAction(text)
    }

    /// Every ayah's glyph rows on each page of this print, or nil where the print has none.
    public func pageRows() async -> [(page: Int, sura: Int, ayah: Int, glyphs: Int)]? {
        await loadPageRows()
    }

    // MARK: Private

    private let visiblePagesProvider: () -> [Page]
    private let show: (Page) -> Void
    private let setBarsVisibleAction: (Bool) -> Void
    private let highlight: (AyahNumber?, Word?) -> Void
    private let stopOtherPageTurnersAction: () -> Void
    private let presenterProvider: () -> UIViewController?
    private let setOverlayAction: (UIViewController) -> Void
    private let showMessageAction: (String) -> Void
    private let loadPageRows: () async -> [(page: Int, sura: Int, ayah: Int, glyphs: Int)]?
}
