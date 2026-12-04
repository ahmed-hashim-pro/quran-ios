//
//  AudioBannerHostPlayback.swift
//  QuranEngine
//

import QuranKit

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

/// The play the host app started, until it ends.
@MainActor
final class AudioBannerHostPlayback {
    // MARK: Internal

    /// Bumped when the host stops its play, so a play still downloading does not start once the download ends.
    private(set) var generation = 0

    /// While true, a playback end is a stop someone asked for rather than the range ending.
    private(set) var stopsByRequest = false

    /// A play asked for before the reciters loaded, run once they have.
    var pending: (@MainActor () -> Void)?

    var isActive: Bool {
        events != nil
    }

    func begin(_ events: @escaping @MainActor (AudioBannerHostEvent) -> Void) {
        self.events = events
    }

    func send(_ event: AudioBannerHostEvent) {
        events?(event)
    }

    /// Tells the host how its play ended, once, and stops telling it anything.
    func end(_ event: AudioBannerHostEvent) {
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

    func stopping(_ stop: () -> Void) {
        let outer = stopsByRequest
        stopsByRequest = true
        defer { stopsByRequest = outer }
        stop()
    }

    // MARK: Private

    private var events: (@MainActor (AudioBannerHostEvent) -> Void)?
}
