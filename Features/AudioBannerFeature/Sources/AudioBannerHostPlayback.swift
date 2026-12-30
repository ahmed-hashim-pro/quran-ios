//
//  AudioBannerHostPlayback.swift
//  QuranEngine
//

import Foundation
import QuranKit

extension Notification.Name {
    /// Posted by the host app, on the main thread, when it starts to play something else. A pause would not do: after an
    /// interruption, Siri's too, the reader resumes by itself.
    public static let quranRecitationShouldStop = Notification.Name("quranRecitationShouldStop")
}

/// What a play the host app started through `AudioBannerViewModel.playForHost` does, as quran_android's audio
/// broadcasts tell My Stream's Memorise.
public enum AudioBannerHostEvent: Equatable, Sendable {
    /// `ayah` started, for the `timesPlayed`th time in its verse repeats (1 the first time).
    case playing(AyahNumber, timesPlayed: Int)
    case paused
    case resumed
    /// The range played to its end.
    case rangeEnded
    /// The play ended before its end: stopped from the reader's audio bar or the lock screen, replaced by another
    /// play, failed, or its download was declined or cancelled.
    case stopped
}

/// What a lesson's teacher play does, as `AudioBannerHostEvent` for a play of the host's, with what a lesson's card
/// shows while it prepares and why a play could not go on.
public enum AudioBannerLessonEvent: Equatable, Sendable {
    case playing(AyahNumber, timesPlayed: Int)
    case paused
    case resumed
    /// The off Wi-Fi question about downloading is showing.
    case askingToDownload
    /// The audio is downloading, before it plays.
    case downloading
    /// The range played to its end.
    case rangeEnded
    /// The play ended before its end: stopped from the reader's audio bar or the lock screen, or replaced by another
    /// play.
    case stopped
    /// The download was declined or cancelled, or it failed; the play ends.
    case downloadFailed
    /// A file could not be played (an empty or corrupt local file was deleted, so the next play downloads it
    /// again); the play ends.
    case playFailed

    // MARK: Internal

    /// What a play that does not tell downloads apart hears, and nil for what it is not told.
    var hostEvent: AudioBannerHostEvent? {
        switch self {
        case .playing(let ayah, let timesPlayed): .playing(ayah, timesPlayed: timesPlayed)
        case .paused: .paused
        case .resumed: .resumed
        case .rangeEnded: .rangeEnded
        case .stopped, .downloadFailed, .playFailed: .stopped
        case .askingToDownload, .downloading: nil
        }
    }
}

/// The play the host app started, until it ends.
@MainActor
final class AudioBannerHostPlayback {
    // MARK: Internal

    /// Bumped when the host stops its play, so a play still downloading does not start once the download ends.
    private(set) var generation = 0

    /// The number of the latest play, the reader's own too. A play that is no longer the latest touches nothing.
    private(set) var latestPlay = 0

    /// While true, a playback end is a stop someone asked for rather than the range ending.
    private(set) var stopsByRequest = false

    /// A play asked for before the reciters loaded, run once they have.
    var pending: (@MainActor () -> Void)?

    var isActive: Bool {
        events != nil
    }

    func begin(_ events: @escaping @MainActor (AudioBannerLessonEvent) -> Void) {
        self.events = events
    }

    func send(_ event: AudioBannerLessonEvent) {
        events?(event)
    }

    /// Tells the host how its play ended, once, and stops telling it anything.
    func end(_ event: AudioBannerLessonEvent) {
        let events = events
        self.events = nil
        events?(event)
    }

    /// The host stopped its play itself: it hears nothing more, and a play still on its way does not start.
    func cancel() {
        events = nil
        pending = nil
        generation += 1
    }

    /// Numbers a new play, which leaves every earlier one behind.
    func newPlay() -> Int {
        latestPlay += 1
        return latestPlay
    }

    func stopping(_ stop: () -> Void) {
        let outer = stopsByRequest
        stopsByRequest = true
        defer { stopsByRequest = outer }
        stop()
    }

    // MARK: Private

    private var events: (@MainActor (AudioBannerLessonEvent) -> Void)?
}
