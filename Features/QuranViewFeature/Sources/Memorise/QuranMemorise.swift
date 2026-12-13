//
//  QuranMemorise.swift
//  QuranEngine
//

import AudioBannerFeature
import QuranKit
import UIKit

/// My Stream's Memorise (Android's hifz), run by the host app over an open reader, as quran_android's HifzReader
/// runs over PagerActivity. Give `QuranBuilder` one only when the reader opens for a Memorise portion; with none,
/// the reader is as before.
///
/// Once the pages are up the reader calls `attach` with a `QuranMemoriseReader`, which the host keeps for as long
/// as it runs the routine. Through it the host:
/// - turns to an ayah's page: `showAyah(_:)`;
/// - plays a run of ayahs with the reader's own audio: `play(from:to:verseRuns:)` plays the range once, each ayah
///   `verseRuns` times, with the reader's reciter, its stream and download rules (and its off Wi-Fi question) and
///   its saved verse and repetition delays; `pause()`, `resume()` and `stop()`;
/// - hears that play through `onAudio`: `.playing(ayah, timesPlayed:)` as each ayah starts (1 the first time),
///   `.paused` and `.resumed` from anywhere (the audio bar, the lock screen, a call), then one end:
///   `.rangeEnded` when it played to its end, or `.stopped` when the audio bar, another play, voice follow, a failure
///   or a declined download ended it first. The host's own `stop()`, or its next `play`, ends it quietly, and nothing
///   comes after an end;
/// - asks `isTranslationShowing` (the voice check cannot run there) and hears `onTranslationShowingChanged`;
/// - lays its step bar over the page with `setBar(_:)`: across the readable width, 8 pt above the reading-mode bar
///   while the bars show and above voice follow's pill and hint while they show, else 24 pt above the safe area's
///   foot; leading and trailing follow the layout direction. The bar sizes its own height, as a `UIHostingController`
///   with `sizingOptions = .intrinsicContentSize` does. `setBar(nil)` removes it;
/// - presents its sheets and alerts from `presenter`, ends the routine in this reader with `end()` and closes the
///   reader with `close()`, as Back does.
///
/// Ayahs passed in belong to `reader.quran`, the open print's. A play asked for before the audio bar has loaded its
/// reciters starts once it has. Everything runs on the main actor.
///
/// `readerLeaving` is called once, after `attach`, when that reader closes for good or another replaces it (not when
/// search or another screen is pushed over it, nor on switching to the translation view): the host stops its audio
/// and lets the reader go.
public struct QuranMemorise {
    // MARK: Lifecycle

    public init(
        attach: @escaping @MainActor (QuranMemoriseReader) -> Void,
        readerLeaving: @escaping @MainActor () -> Void
    ) {
        self.attach = attach
        self.readerLeaving = readerLeaving
    }

    // MARK: Public

    public var attach: @MainActor (QuranMemoriseReader) -> Void
    public var readerLeaving: @MainActor () -> Void
}

/// What the reader's audio did with the range the host played; see `QuranMemorise`.
public enum QuranMemoriseAudio: Equatable, Sendable {
    case playing(AyahNumber, timesPlayed: Int)
    case paused
    case resumed
    case rangeEnded
    case stopped
}

/// What Memorise drives in the reader, handed to it by `QuranMemorise.attach`.
@MainActor
public final class QuranMemoriseReader {
    // MARK: Lifecycle

    init(
        quran: Quran,
        reading: Reading,
        isTranslationShowing: @escaping () -> Bool,
        presenter: @escaping () -> UIViewController?,
        show: @escaping (AyahNumber) -> Void,
        play: @escaping (AyahNumber, AyahNumber, Int, @escaping @MainActor (AudioBannerHostEvent) -> Void) -> Void,
        pause: @escaping () -> Void,
        resume: @escaping () -> Void,
        stop: @escaping () -> Void,
        setBar: @escaping (UIViewController?) -> Void,
        end: @escaping () -> Void,
        close: @escaping () -> Void
    ) {
        self.quran = quran
        self.reading = reading
        isTranslationShowingProvider = isTranslationShowing
        presenterProvider = presenter
        showAction = show
        playAction = play
        pauseAction = pause
        resumeAction = resume
        stopAction = stop
        setBarAction = setBar
        endAction = end
        closeAction = close
    }

    // MARK: Public

    /// The open print's Quran: ayahs passed in belong to it.
    public let quran: Quran
    public let reading: Reading

    /// What the range played with `play(from:to:verseRuns:)` does, until it ends.
    public var onAudio: ((QuranMemoriseAudio) -> Void)?
    /// The reader switched between the Mushaf and the translation view; true for the translation view.
    public var onTranslationShowingChanged: ((Bool) -> Void)?

    public var isTranslationShowing: Bool {
        isTranslationShowingProvider()
    }

    /// The controller sheets and alerts present from.
    public var presenter: UIViewController? {
        presenterProvider()
    }

    /// Shows the page `ayah` is on, unless it shows already.
    public func showAyah(_ ayah: AyahNumber) {
        showAction(ayah)
    }

    /// Plays `from` to `to` once, each ayah `verseRuns` times, in place of whatever plays; a play of the host's before
    /// it ends quietly.
    public func play(from: AyahNumber, to: AyahNumber, verseRuns: Int) {
        playAction(from, to, verseRuns) { [weak self] event in
            self?.onAudio?(QuranMemoriseAudio(event))
        }
    }

    public func pause() {
        pauseAction()
    }

    public func resume() {
        resumeAction()
    }

    /// Stops the range played with `play(from:to:verseRuns:)`, also while it downloads; `onAudio` hears nothing.
    public func stop() {
        stopAction()
    }

    /// Lays `viewController` over the page as the step bar, in place of any before it; nil removes it.
    public func setBar(_ viewController: UIViewController?) {
        setBarAction(viewController)
    }

    /// The routine is over while the reader stays: the reader lets go of it, as when it closes, but without calling
    /// `readerLeaving`, and Learn with the teacher may start in it. Remove the step bar and stop the audio first.
    public func end() {
        endAction()
    }

    /// Closes the reader, as Back does.
    public func close() {
        closeAction()
    }

    // MARK: Internal

    func translationShowingChanged(_ showing: Bool) {
        onTranslationShowingChanged?(showing)
    }

    // MARK: Private

    private let isTranslationShowingProvider: () -> Bool
    private let presenterProvider: () -> UIViewController?
    private let showAction: (AyahNumber) -> Void
    private let playAction: (AyahNumber, AyahNumber, Int, @escaping @MainActor (AudioBannerHostEvent) -> Void) -> Void
    private let pauseAction: () -> Void
    private let resumeAction: () -> Void
    private let stopAction: () -> Void
    private let setBarAction: (UIViewController?) -> Void
    private let endAction: () -> Void
    private let closeAction: () -> Void
}

extension QuranMemoriseAudio {
    init(_ event: AudioBannerHostEvent) {
        switch event {
        case .playing(let ayah, let timesPlayed): self = .playing(ayah, timesPlayed: timesPlayed)
        case .paused: self = .paused
        case .resumed: self = .resumed
        case .rangeEnded: self = .rangeEnded
        case .stopped: self = .stopped
        }
    }
}
