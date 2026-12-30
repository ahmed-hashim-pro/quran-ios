//
//  QuranTeach.swift
//  QuranEngine
//

import AudioBannerFeature
import QuranKit
import UIKit

/// My Stream's Learn with the teacher (Android's Mushaf al-Mu'allim), run by the host app over an open reader as
/// quran_android's TeachReader runs over PagerActivity. A lesson can start in any reader while it is open, so give
/// `QuranBuilder` one for every reader; with none, the reader is as before.
///
/// The reader shows two ways in, both answered by the host, which then runs the lesson through the
/// `QuranTeachReader` that `attach` gave it:
/// - Learn with the teacher in the More menu, in the Mushaf view of a print voice follow suits, while `isOn` and no
///   Memorise runs in this reader: `learnFromPage` gets the first ayah of the page on screen;
/// - Learn from here in the ayah menu, in the Mushaf view, while `isOn`: `learnFromHere` gets that ayah. When Memorise
///   runs the host asks to stop it first, and ends it with `QuranMemoriseReader.end()`.
///
/// `playPressed`, `readerPlayed` and `backTapped` are told while a lesson may be running, and must do nothing when none is:
/// - the audio bar's Play: true when the lesson took it, as "hear the teacher again", which starts no recitation;
/// - the reader started a recitation of its own (the bar's Play, an ayah's Play, Read & listen, the lock screen, or
///   voice follow's Listen): the lesson is over. Never told for `QuranTeachReader.play`;
/// - Back, before auto turn and voice follow: true when the lesson took it, to end and stay in the reader.
///
/// `readerLeaving` is called once, after `attach`, when that reader closes for good or another replaces it (not when
/// search or another screen is pushed over it, nor on switching to the translation view). The host ends its lesson,
/// stops its audio and lets the reader go.
public struct QuranTeach {
    // MARK: Lifecycle

    public init(
        isOn: @escaping @MainActor () -> Bool,
        attach: @escaping @MainActor (QuranTeachReader) -> Void,
        learnFromPage: @escaping @MainActor (AyahNumber) -> Void,
        learnFromHere: @escaping @MainActor (AyahNumber) -> Void,
        playPressed: @escaping @MainActor () -> Bool,
        readerPlayed: @escaping @MainActor () -> Void,
        backTapped: @escaping @MainActor () -> Bool,
        readerLeaving: @escaping @MainActor () -> Void
    ) {
        self.isOn = isOn
        self.attach = attach
        self.learnFromPage = learnFromPage
        self.learnFromHere = learnFromHere
        self.playPressed = playPressed
        self.readerPlayed = readerPlayed
        self.backTapped = backTapped
        self.readerLeaving = readerLeaving
    }

    // MARK: Public

    /// The host's kill switch: false hides both ways in. Asked each time a menu opens.
    public var isOn: @MainActor () -> Bool
    /// The reader is ready, with its pages.
    public var attach: @MainActor (QuranTeachReader) -> Void
    public var learnFromPage: @MainActor (AyahNumber) -> Void
    public var learnFromHere: @MainActor (AyahNumber) -> Void
    public var playPressed: @MainActor () -> Bool
    public var readerPlayed: @MainActor () -> Void
    public var backTapped: @MainActor () -> Bool
    public var readerLeaving: @MainActor () -> Void
}

/// What the reader's audio did with the range the host played; see `QuranTeachReader.play`.
public enum QuranTeachAudio: Equatable, Sendable {
    /// `ayah` started, for the `timesPlayed`th time in its verse repeats (always 1 here); it starts again each time the
    /// range plays again.
    case playing(AyahNumber, timesPlayed: Int)
    case paused
    case resumed
    /// The question about downloading off Wi-Fi is showing; the answer carries on or ends the play.
    case askingToDownload
    /// The audio is downloading before it plays.
    case downloading
    /// The range played all its times to the end.
    case rangeEnded
    /// Ended before its end: the audio bar's Stop, the lock screen, or another play replaced it.
    case stopped
    /// The question was declined, the download cancelled or it failed. The play ended.
    case downloadFailed
    /// A file could not be played (an empty or corrupt local file; it was deleted, so a new play downloads it again).
    /// The play ended.
    case playFailed
}

/// What a lesson drives in the reader, handed to the host by `QuranTeach.attach`.
///
/// Ayahs passed in belong to `quran`, the open print's. Everything runs on the main actor.
@MainActor
public final class QuranTeachReader {
    // MARK: Lifecycle

    init(
        quran: Quran,
        reading: Reading,
        isTranslationShowing: @escaping () -> Bool,
        isOnScreen: @escaping () -> Bool,
        presenter: @escaping () -> UIViewController?,
        show: @escaping (AyahNumber) -> Void,
        highlight: @escaping (AyahNumber?, AyahNumber?) -> Void,
        frame: @escaping (AyahNumber, AyahNumber) -> CGRect?,
        play: @escaping (String, AyahNumber, AyahNumber, Int, Bool, @escaping @MainActor (AudioBannerLessonEvent) -> Void) -> Bool,
        pause: @escaping () -> Void,
        resume: @escaping () -> Void,
        stop: @escaping () -> Void,
        span: @escaping (String, Int, Int, Int) async -> Int,
        joined: @escaping (String, Int) async -> Set<Int>,
        download: @escaping (String, Sura) -> URL?,
        setBar: @escaping (UIViewController?, Bool) -> Void,
        showTeacher: @escaping (String?) -> Void
    ) {
        self.quran = quran
        self.reading = reading
        isTranslationShowingProvider = isTranslationShowing
        isOnScreenProvider = isOnScreen
        presenterProvider = presenter
        showAction = show
        highlightAction = highlight
        frameProvider = frame
        playAction = play
        pauseAction = pause
        resumeAction = resume
        stopAction = stop
        spanProvider = span
        joinedProvider = joined
        downloadProvider = download
        setBarAction = setBar
        showTeacherAction = showTeacher
    }

    // MARK: Public

    /// The open print's Quran: ayahs passed in belong to it.
    public let quran: Quran
    public let reading: Reading

    /// What the range played with `play` does, until it ends.
    public var onAudio: ((QuranTeachAudio) -> Void)?
    /// The reader switched between the Mushaf and the translation view; true for the translation view.
    public var onTranslationShowingChanged: ((Bool) -> Void)?
    /// `isOnScreen` changed.
    public var onOnScreenChanged: ((Bool) -> Void)?

    public var isTranslationShowing: Bool {
        isTranslationShowingProvider()
    }

    /// The reader is on screen and the app active, as Android's reader is between onResume and onPause: the microphone
    /// opens only then, and a play asked for while away waits for it. False while a system dialog is up.
    public var isOnScreen: Bool {
        isOnScreenProvider()
    }

    /// The controller sheets and alerts present from.
    public var presenter: UIViewController? {
        presenterProvider()
    }

    /// Shows the page `ayah` is on, unless it shows already.
    public func showAyah(_ ayah: AyahNumber) {
        showAction(ayah)
    }

    /// Paints ayahs `from` to `to` as one selection, the lesson's piece, in place of the one before. It never scrolls
    /// the page; `showAyah` does.
    public func highlightPiece(from: AyahNumber, to: AyahNumber) {
        highlightAction(from, to)
    }

    public func clearPiece() {
        highlightAction(nil, nil)
    }

    /// The frame, in window coordinates, that ayahs `from` to `to` cover on the pages in view, or nil when none of them
    /// is on a page in view or the view is the translation. The host moves its card to the top when it would cover this.
    public func pieceFrame(from: AyahNumber, to: AyahNumber) -> CGRect? {
        frameProvider(from, to)
    }

    /// Plays `from` to `to` `times` times, each ayah once, with the reciter whose `path` in the reciter list is
    /// `reciterPath` (`husary`, `minshawi_murattal`), in place of whatever plays, without changing the picked or the
    /// saved reciter or the recent ones. It streams or downloads by the reader's own rules and asks its own off Wi-Fi
    /// question. The range's last ayah ends at the end of its last word, from the teacher's timing database, when that
    /// has word timings; otherwise where it ordinarily would. `onAudio` hears it. False when no reciter has that path,
    /// and nothing plays. Before the reader's audio bar has loaded, the play waits for it. The reader plays whatever
    /// the host asks while it is away; waiting for `isOnScreen` is the host's. With `allowingDownload` the off Wi-Fi
    /// question is not asked: the host asked its own.
    @discardableResult
    public func play(reciterPath: String, from: AyahNumber, to: AyahNumber, times: Int, allowingDownload: Bool = false) -> Bool {
        playAction(reciterPath, from, to, times, allowingDownload) { [weak self] event in
            self?.onAudio?(QuranTeachAudio(event))
        }
    }

    public func pause() {
        pauseAction()
    }

    public func resume() {
        resumeAction()
    }

    /// Stops the play, also while it asks or downloads: `onAudio` hears nothing, and a download that finishes later
    /// does not start it.
    public func stop() {
        stopAction()
    }

    /// One reading of ayahs `from` to `to` of `sura` by the reciter at `reciterPath`, in milliseconds, from its timing
    /// database when that is on the phone. Begin is the start of `from`; end is the stop of `to` (the end of its last
    /// word), else the start of the next ayah, else the end of the sura. Zero when unknown.
    public func teacherSpanMs(reciterPath: String, sura: Int, from: Int, to: Int) async -> Int {
        await spanProvider(reciterPath, sura, from, to)
    }

    /// The ayahs of `sura` the reciter at `reciterPath` reads together with the next one: none until its timing database
    /// is on the phone.
    public func teacherJoinedAyahs(reciterPath: String, sura: Int) async -> Set<Int> {
        await joinedProvider(reciterPath, sura)
    }

    /// The file a play of `sura` by the reciter at `reciterPath` would download first, or nil when it is on the phone or
    /// streamed. The slow readings' files run to hundreds of MB, so the host asks first.
    public func teacherDownloadURL(reciterPath: String, sura: Sura) -> URL? {
        downloadProvider(reciterPath, sura)
    }

    /// Lays `viewController` over the page as the lesson's card, in place of any before it; nil removes it. At the
    /// foot, as Memorise's bar: across the readable width above the reader's bars and voice follow's pill. With
    /// `atTop`, below the top bar while it shows, else near the top of the page. The bar sizes its own height, as a
    /// `UIHostingController` with `sizingOptions = .intrinsicContentSize` does.
    public func setBar(_ viewController: UIViewController?, atTop: Bool = false) {
        setBarAction(viewController, atTop)
    }

    /// While set, the audio bar shows this as the reciter, as a lesson shows its teacher; nil shows the picked reciter
    /// again. Display only. It stays when the bar is rebuilt.
    public func showTeacherInBar(name: String?) {
        showTeacherAction(name)
    }

    // MARK: Internal

    func translationShowingChanged(_ showing: Bool) {
        onTranslationShowingChanged?(showing)
    }

    func onScreenChanged(_ onScreen: Bool) {
        onOnScreenChanged?(onScreen)
    }

    // MARK: Private

    private let isTranslationShowingProvider: () -> Bool
    private let isOnScreenProvider: () -> Bool
    private let presenterProvider: () -> UIViewController?
    private let showAction: (AyahNumber) -> Void
    private let highlightAction: (AyahNumber?, AyahNumber?) -> Void
    private let frameProvider: (AyahNumber, AyahNumber) -> CGRect?
    private let playAction: (String, AyahNumber, AyahNumber, Int, Bool, @escaping @MainActor (AudioBannerLessonEvent) -> Void) -> Bool
    private let pauseAction: () -> Void
    private let resumeAction: () -> Void
    private let stopAction: () -> Void
    private let spanProvider: (String, Int, Int, Int) async -> Int
    private let joinedProvider: (String, Int) async -> Set<Int>
    private let downloadProvider: (String, Sura) -> URL?
    private let setBarAction: (UIViewController?, Bool) -> Void
    private let showTeacherAction: (String?) -> Void
}

extension QuranTeachAudio {
    init(_ event: AudioBannerLessonEvent) {
        switch event {
        case .playing(let ayah, let timesPlayed): self = .playing(ayah, timesPlayed: timesPlayed)
        case .paused: self = .paused
        case .resumed: self = .resumed
        case .askingToDownload: self = .askingToDownload
        case .downloading: self = .downloading
        case .rangeEnded: self = .rangeEnded
        case .stopped: self = .stopped
        case .downloadFailed: self = .downloadFailed
        case .playFailed: self = .playFailed
        }
    }
}
