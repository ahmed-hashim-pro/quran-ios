//
//  QuranHostChrome.swift
//  QuranEngine
//

import CoreGraphics
import Foundation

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
    /// `anchor`: where the control is, in window coordinates; only More uses it.
    case menu(QuranHostMenuItem, anchor: CGRect?)
}
