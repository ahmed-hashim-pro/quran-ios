//
//  QueuePlayer.swift
//  QueuePlayer
//
//  Created by Afifi, Mohamed on 4/23/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import AVFoundation
import QuranAudio

public struct QueuePlayerActions: Sendable {
    // MARK: Lifecycle

    public init(
        playbackEnded: @Sendable @MainActor @escaping () -> Void,
        playbackRateChanged: @Sendable @MainActor @escaping (Float) -> Void,
        audioFrameChanged: @Sendable @MainActor @escaping (Int, Int, Int, AVPlayerItem, TimeInterval?) -> Void,
        durationLoaded: @Sendable @MainActor @escaping (TimeInterval) -> Void,
        playbackFailed: @Sendable @MainActor @escaping (URL) -> Void = { _ in }
    ) {
        self.playbackEnded = playbackEnded
        self.playbackRateChanged = playbackRateChanged
        self.audioFrameChanged = audioFrameChanged
        self.durationLoaded = durationLoaded
        self.playbackFailed = playbackFailed
    }

    // MARK: Internal

    let playbackEnded: @Sendable @MainActor () -> Void
    let playbackRateChanged: @Sendable @MainActor (Float) -> Void
    /// File index, frame index, the time the frame is playing in its repeats (1 the first time, and every time
    /// when it repeats without end), the playing item, and its file's duration (`nil` while it loads).
    let audioFrameChanged: @Sendable @MainActor (Int, Int, Int, AVPlayerItem, TimeInterval?) -> Void
    /// The playing file's duration finished loading; zero when it couldn't be read.
    let durationLoaded: @Sendable @MainActor (TimeInterval) -> Void
    /// The playing file could not be played, such as an empty or corrupt one. It comes before the playback ends.
    let playbackFailed: @Sendable @MainActor (URL) -> Void
}

@MainActor
public class QueuePlayer {
    // MARK: Lifecycle

    public convenience init() {
        self.init(sleep: { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) })
    }

    init(sleep: @escaping VerseDelaySleep) {
        self.sleep = sleep
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
    }

    // MARK: Open

    open func play(request: AudioRequest, rate: Float) {
        player = AudioPlayer(request: request, rate: rate, sleep: sleep)
        player?.actions = newPlayerActions()
        player?.startPlaying()
    }

    // MARK: Public

    public var actions: QueuePlayerActions?

    public func pause() {
        player?.pause()
    }

    public func setRate(_ rate: Float) {
        player?.setRate(rate)
    }

    public func resume() {
        player?.resume()
    }

    public func stop() {
        player?.stop()
    }

    public func stepForward() {
        player?.stepForward()
    }

    /// Changes how many times each frame plays from now on, without restarting playback.
    public func setFrameRuns(_ runs: Runs) {
        player?.setFrameRuns(runs)
    }

    /// Changes the frame and request runs and the delays from now on, without restarting playback.
    public func setRepeats(frameRuns: Runs, requestRuns: Runs, verseDelay: VerseDelay, repetitionDelay: RepetitionDelay) {
        player?.setRepeats(
            frameRuns: frameRuns,
            requestRuns: requestRuns,
            verseDelay: verseDelay,
            repetitionDelay: repetitionDelay
        )
    }

    public func stepBackward() {
        player?.stepBackgward()
    }

    // MARK: Private

    private let sleep: VerseDelaySleep

    private var player: AudioPlayer? {
        didSet {
            oldValue?.actions = nil
        }
    }

    private func playbackEnded() {
        player = nil
        actions?.playbackEnded()
    }

    private func newPlayerActions() -> QueuePlayerActions {
        QueuePlayerActions(
            playbackEnded: { [weak self] in
                self?.playbackEnded()
            },
            playbackRateChanged: { [weak self] in
                self?.actions?.playbackRateChanged($0)
            },
            audioFrameChanged: { [weak self] in
                self?.actions?.audioFrameChanged($0, $1, $2, $3, $4)
            },
            durationLoaded: { [weak self] in
                self?.actions?.durationLoaded($0)
            },
            playbackFailed: { [weak self] in
                self?.actions?.playbackFailed($0)
            }
        )
    }
}
