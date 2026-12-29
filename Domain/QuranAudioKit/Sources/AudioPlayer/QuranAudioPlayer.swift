//
//  QuranAudioPlayer.swift
//  Quran
//
//  Created by Afifi, Mohamed on 4/28/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import AVFoundation
import QueuePlayer
import QuranAudio
import QuranKit
import ReciterService
import VLogging

public struct QuranAudioPlayerActions: Sendable {
    // MARK: Lifecycle

    public init(
        playbackEnded: @Sendable @MainActor @escaping () -> Void,
        playbackPaused: @Sendable @MainActor @escaping () -> Void,
        playbackResumed: @Sendable @MainActor @escaping () -> Void,
        playing: @Sendable @MainActor @escaping (_ ayah: AyahNumber, _ timesPlayed: Int) -> Void,
        playbackFailed: @Sendable @MainActor @escaping () -> Void = {}
    ) {
        self.playbackEnded = playbackEnded
        self.playbackPaused = playbackPaused
        self.playbackResumed = playbackResumed
        self.playing = playing
        self.playbackFailed = playbackFailed
    }

    // MARK: Internal

    let playbackEnded: @Sendable @MainActor () -> Void
    let playbackPaused: @Sendable @MainActor () -> Void
    let playbackResumed: @Sendable @MainActor () -> Void
    /// The ayah starting, and the time it is playing in its verse repeats (1 the first time), as quran_android's
    /// audio broadcast carries `times_played`.
    let playing: @Sendable @MainActor (_ ayah: AyahNumber, _ timesPlayed: Int) -> Void
    /// A file could not be played; a local one is deleted, so the next play downloads it again. The playback ends
    /// right after.
    let playbackFailed: @Sendable @MainActor () -> Void
}

@MainActor
public class QuranAudioPlayer {
    // MARK: Lifecycle

    init(player: QueuingPlayer) {
        self.player = player
        unzipper = AudioUnzipper()
    }

    public convenience init() {
        self.init(player: QueuePlayer())
    }

    // MARK: Public

    public var actions: QuranAudioPlayerActions?

    public func setActions(_ actions: QuranAudioPlayerActions) {
        self.actions = actions
    }

    // MARK: - Playback Controls

    public func pauseAudio() {
        player.pause()
    }

    public func resumeAudio() {
        player.resume()
    }

    public func stopAudio() {
        player.stop()
    }

    public func stepForward() {
        player.stepForward()
    }

    public func stepBackward() {
        player.stepBackward()
    }

    public func setRate(_ rate: Float) {
        player.setRate(rate)
    }

    /// Changes how many times each verse of the playing range plays, keeping its place, as quran_android's audio bar does.
    public func setVerseRuns(_ runs: Runs) {
        player.setFrameRuns(runs)
    }

    /// Changes the playing range's repeats and delays, keeping its place, as quran_android's audio panel does
    /// when it applies to the range already playing.
    public func setRepeats(verseRuns: Runs, listRuns: Runs, verseDelay: VerseDelay, repetitionDelay: RepetitionDelay) {
        player.setRepeats(frameRuns: verseRuns, requestRuns: listRuns, verseDelay: verseDelay, repetitionDelay: repetitionDelay)
    }

    // MARK: - Play

    /// False when `stillWanted` said no once the request was ready, and nothing was played.
    @discardableResult
    public func play(
        reciter: Reciter,
        rate: Float,
        from start: AyahNumber,
        to end: AyahNumber,
        verseRuns: Runs,
        listRuns: Runs,
        verseDelay: VerseDelay = .none,
        repetitionDelay: RepetitionDelay = .none,
        streaming: Bool = false,
        teaching: Bool = false,
        stillWanted: @MainActor () -> Bool = { true }
    ) async throws -> Bool {
        let details: [String: Any] = [
            "startAyah": start,
            "to": end,
            "reciter": reciter,
            "verseRuns": verseRuns,
            "listRuns": listRuns,
            "verseDelay": verseDelay,
            "repetitionDelay": repetitionDelay,
            "streaming": streaming,
            "teaching": teaching,
        ]
        logger.notice("Playing \(details.map { "\($0): \($1)" }.joined(separator: ", "))")
        try await unzipper.unzip(reciter: reciter)

        let builder = getAudioRequestBuilder(for: reciter)
        var audioRequest = try await builder.buildRequest(with: reciter, from: start, to: end, frameRuns: verseRuns, requestRuns: listRuns, streaming: streaming, teaching: teaching)
        audioRequest = audioRequest.withVerseDelay(verseDelay)
        audioRequest = audioRequest.withRepetitionDelay(repetitionDelay)
        let request = audioRequest.getRequest()
        guard stillWanted() else {
            return false
        }
        willPlay(request)
        self.audioRequest = audioRequest
        player.actions = newPlayerActions()
        player.play(request: request, rate: rate)
        return true
    }

    // MARK: Private

    private let player: QueuingPlayer
    private let unzipper: AudioUnzipper
    private let nowPlaying = NowPlayingUpdater(center: .default())

    private let gappedAudioRequestBuilder: QuranAudioRequestBuilder = GappedAudioRequestBuilder()
    private let gaplessAudioRequestBuilder: QuranAudioRequestBuilder = GaplessAudioRequestBuilder()
    private var audioRequest: QuranAudioRequest?

    // MARK: - AudioPlayerActions

    private func playbackEnded() {
        nowPlaying.clear()
        actions?.playbackEnded()
        // not interested to get more notifications
        player.actions = nil
        audioRequest = nil
    }

    private func playbackRateChanged(rate: Float) {
        nowPlaying.update(rate: rate)
        if rate > 0.1 {
            actions?.playbackResumed()
        } else {
            actions?.playbackPaused()
        }
    }

    private func audioFrameChanged(fileIndex: Int, frameIndex: Int, timesPlayed: Int, playerItem: AVPlayerItem, duration: TimeInterval?) {
        guard let audioRequest else {
            return
        }

        let info = audioRequest.getPlayerInfo(for: fileIndex)
        nowPlaying.update(info: info)
        nowPlaying.update(playingIndex: fileIndex)
        // Zero until `durationLoaded(_:)`, so the previous file's duration never shows.
        nowPlaying.update(duration: duration ?? 0)
        nowPlaying.update(elapsedTime: playerItem.currentTime().seconds)

        let ayah = audioRequest.getAyahNumberFrom(fileIndex: fileIndex, frameIndex: frameIndex)
        actions?.playing(ayah, timesPlayed)
    }

    private func playbackFailed(url: URL) {
        logger.error("Cannot play \(url)")
        if url.isFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        actions?.playbackFailed()
    }

    private func durationLoaded(_ duration: TimeInterval) {
        guard audioRequest != nil else {
            return
        }
        nowPlaying.update(duration: duration)
    }

    private func willPlay(_ request: AudioRequest) {
        nowPlaying.clear()
        nowPlaying.update(count: request.files.count)
    }

    private func getAudioRequestBuilder(for reciter: Reciter) -> QuranAudioRequestBuilder {
        switch reciter.audioType {
        case .gapless: return gaplessAudioRequestBuilder
        case .gapped: return gappedAudioRequestBuilder
        }
    }

    private func newPlayerActions() -> QueuePlayerActions {
        QueuePlayerActions(
            playbackEnded: { [weak self] in
                self?.playbackEnded()
            },
            playbackRateChanged: { [weak self] rate in
                self?.playbackRateChanged(rate: rate)
            },
            audioFrameChanged: { [weak self] in
                self?.audioFrameChanged(fileIndex: $0, frameIndex: $1, timesPlayed: $2, playerItem: $3, duration: $4)
            },
            durationLoaded: { [weak self] in
                self?.durationLoaded($0)
            },
            playbackFailed: { [weak self] in
                self?.playbackFailed(url: $0)
            }
        )
    }
}
