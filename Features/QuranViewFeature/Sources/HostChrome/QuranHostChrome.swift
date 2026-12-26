//
//  QuranHostChrome.swift
//  QuranEngine
//

import CoreGraphics
import Foundation
import QuranKit
import QuranTextKit

/// Lets a host that draws the reader's bars itself, as My Stream's Mac window does, read the reader's state and run
/// the same functions the reader's own buttons run. The reader then shows neither its navigation bar nor its reading
/// modes; everything else stays its own. Given to `QuranBuilder`, it is asked once, with the reader to talk to.
public struct QuranHostChrome {
    // MARK: Lifecycle

    public init(attach: @escaping @MainActor (QuranHostReader) -> Void) {
        self.attach = attach
    }

    // MARK: Internal

    let attach: @MainActor (QuranHostReader) -> Void
}

public enum QuranHostTheme: String, Equatable, Sendable {
    case day
    case sepia
    case night
}

public enum QuranHostAudio: String, Equatable, Sendable {
    case stopped
    case playing
    case paused
    case downloading
    case confirmingDownload
}

/// Why the reader's controls other than Back are not for the host to use.
public enum QuranHostBusy: String, Equatable, Sendable {
    case none
    case autoTurn
    case voiceFollow
    case covered
    /// The pages are downloading or failed to; only Back works.
    case noPages
}

public enum QuranHostFeature: String, Hashable, Sendable {
    case search
    case print
    case audioManager
    case autoTurn
    case voiceFollow
    case teach
    case help
}

public enum QuranHostMenuItem: String, CaseIterable, Sendable {
    case goTo
    case search
    case autoTurn
    case autoTurnSpeed
    case voiceFollowSettings
    case teach
    case print
    case translations
    case themeSettings
    case audioManager
    case help
    case more
}

public enum QuranHostAyahAction: String, CaseIterable, Sendable {
    case play
    case tag
    case copy
    case shareText
    case shareImage
    case translation
    case menu
}

/// The ayah the host has selected on the page.
public struct QuranHostSelection: Equatable, Sendable {
    // MARK: Lifecycle

    init(verse: AyahNumber, page: Page, actions: Set<QuranHostAyahAction>, translationIds: [Int]) {
        self.verse = verse
        shownPage = page
        self.actions = actions
        self.translationIds = translationIds
    }

    // MARK: Public

    public let actions: Set<QuranHostAyahAction>
    public let translationIds: [Int]

    public var sura: Int { verse.sura.suraNumber }
    public var ayah: Int { verse.ayah }
    /// A shown page that draws the ayah, which for a split ayah is not always its own.
    public var page: Int { shownPage.pageNumber }

    // MARK: Internal

    let verse: AyahNumber

    // MARK: Private

    private let shownPage: Page
}

public struct QuranHostAyahText: Equatable, Sendable {
    public let sura: Int
    public let ayah: Int
    /// Nil on a print whose text the ayah menu does not share.
    public let arabic: String?
    public let translations: [QuranHostAyahTranslation]
    /// The load failed, which is not the same as having no translation to show.
    public let failed: Bool
}

public struct QuranHostAyahTranslation: Equatable, Sendable {
    public let name: String
    public let languageCode: String
    public let text: String
    public let rightToLeft: Bool
}

extension QuranHostAyahText {
    /// `study` is nil when it failed to load: the ayah still gets a text, a failed one, so the host stops waiting.
    static func make(for ayah: AyahNumber, study: ShareableVerseStudy?, showsArabic: Bool) -> QuranHostAyahText {
        QuranHostAyahText(
            sura: ayah.sura.suraNumber,
            ayah: ayah.ayah,
            arabic: showsArabic ? study?.arabic : nil,
            translations: (study?.translations ?? []).map { translation in
                QuranHostAyahTranslation(
                    name: translation.name,
                    languageCode: translation.languageCode,
                    text: translation.text,
                    rightToLeft: translation.isRightToLeft
                )
            },
            failed: study == nil
        )
    }
}

public struct QuranHostState: Equatable, Sendable {
    public var page = 1
    public var pages: [Int] = []
    public var pageCount = 604
    public var sura = 1
    public var suras: [Int] = []
    public var juz = 1
    public var quarter: Int?
    public var printName = ""
    public var translation = false
    public var pageBookmarked = false
    public var focus = false
    public var barsShown = true
    public var theme = QuranHostTheme.day
    public var audio = QuranHostAudio.stopped
    public var busy = QuranHostBusy.none
    public var available: Set<QuranHostFeature> = []
    public var selection: QuranHostSelection?
}

extension QuranHostState {
    /// `visible` is where the reader was sent; `shown` is the whole spread around it.
    mutating func place(visible: [Page], shown: [Page]) {
        let asked = visible.sorted().first
        let spread = shown.sorted()
        page = asked?.pageNumber ?? 1
        pages = spread.map(\.pageNumber)
        sura = asked?.startSura.suraNumber ?? 1
        suras = spread.flatMap(\.suras).map(\.suraNumber).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        juz = asked?.startJuz.juzNumber ?? 1
        quarter = asked?.quarter?.quarterNumber
    }
}

public enum QuranHostCommand: Equatable, Sendable {
    case back
    case goToPage(Int)
    case turn(Int)
    case showBars
    case play
    case pause
    case resume
    case stop
    case toggleBookmark
    case setTheme(QuranHostTheme)
    case setTranslation(Bool)
    case toggleVoiceFollow
    case clearSelection
    /// `anchor`: as for `menu`; where the control is, for what opens beside it.
    case ayah(QuranHostAyahAction, anchor: CGRect?)
    /// `anchor`: where the control is, in window coordinates; only More uses it.
    case menu(QuranHostMenuItem, anchor: CGRect?)
}
