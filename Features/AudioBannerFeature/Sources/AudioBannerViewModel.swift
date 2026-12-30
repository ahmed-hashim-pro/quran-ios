//
//  AudioBannerViewModel.swift
//  Quran
//
//  Created by Afifi, Mohamed on 4/7/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import AdvancedAudioOptionsFeature
import Analytics
import AudioTimingService
import BatchDownloader
import Combine
import Crashing
import Foundation
import Localization
import NetworkSupport
import NoorUI
import QueuePlayer
import QuranAudio
import QuranAudioKit
import QuranKit
import ReciterListFeature
import ReciterService
import SwiftUI
import SystemDependencies
import UIKit
import UIx
import Utilities
import VLogging

@MainActor
public protocol AudioBannerListener: AnyObject {
    var visiblePages: [Page] { get }
    func highlightReadingAyah(_ ayah: AyahNumber?)
}

enum PlaybackState {
    case playing
    case paused
    case stopped
    case downloading(progress: Double)
    case confirmingDownload

    var crashContextValue: String {
        switch self {
        case .playing: "playing"
        case .paused: "paused"
        case .stopped: "stopped"
        case .downloading: "downloading"
        case .confirmingDownload: "confirming_download"
        }
    }
}

@MainActor
public final class AudioBannerViewModel: ObservableObject {
    typealias AudioRange = (start: AyahNumber, end: AyahNumber)

    // MARK: Lifecycle

    init(
        analytics: AnalyticsLibrary,
        reciterRetreiver: ReciterDataRetriever,
        recentRecitersService: RecentRecitersService,
        audioPlayer: QuranAudioPlayer,
        downloader: QuranAudioDownloader,
        reciterListBuilder: ReciterListBuilder,
        advancedAudioOptionsBuilder: AdvancedAudioOptionsBuilder,
        networkConnection: NetworkConnection
    ) {
        self.analytics = analytics
        self.reciterRetreiver = reciterRetreiver
        self.recentRecitersService = recentRecitersService
        self.audioPlayer = audioPlayer
        self.downloader = downloader
        self.reciterListBuilder = reciterListBuilder
        self.advancedAudioOptionsBuilder = advancedAudioOptionsBuilder
        self.networkConnection = networkConnection
        crashContext.setAudioState(playingState.crashContextValue)
        crashContext.setAudioReciter(id: nil)
        crashContext.clearPlayingAyah()
        crashContext.setAdvancedAudioOptionsPhase("idle")

        setUpAudioPlayerActions()
        setUpRemoteCommandHandler()
    }

    // MARK: Public

    public func play(from: AyahNumber, to: AyahNumber?, repeatVerses: Bool) {
        logger.info("AudioBanner: playing from \(from) to \(String(describing: to))")
        analytics.playFrom(menu: true)
        play(
            from: from,
            to: to,
            verseRuns: AudioPreferences.shared.verseRuns,
            listRuns: repeatVerses ? .indefinite : AudioPreferences.shared.listRuns,
            verseDelay: AudioPreferences.shared.verseDelay,
            repetitionDelay: AudioPreferences.shared.repetitionDelay
        )
    }

    /// True while a recitation plays, not while it is paused: My Stream's auto page turn gives way to it.
    public var isReciting: Bool {
        if case .playing = playingState { true } else { false }
    }

    /// My Stream's voice follow stops a recitation, playing or paused, before it listens.
    public func stopRecitation() {
        switch playingState {
        case .playing, .paused:
            stop()
        case .stopped, .downloading, .confirmingDownload:
            break
        }
    }

    /// My Stream's Memorise: plays `from` to `to` once, each ayah `verseRuns` times, with the reader's reciter, its
    /// stream and download rules and its saved delays, in place of whatever plays. `events` hears this play until it
    /// ends, and nothing after; a host play before it ends quietly, as `stopHostPlayback()` ends it. A play asked for
    /// before the reciters load starts once they have.
    public func playForHost(
        from: AyahNumber,
        to: AyahNumber,
        verseRuns: Int,
        events: @escaping @MainActor (AudioBannerHostEvent) -> Void
    ) {
        guard hasStarted else {
            host.pending = { [weak self] in self?.playForHost(from: from, to: to, verseRuns: verseRuns, events: events) }
            return
        }
        host.pending = nil
        guard selectedReciter != nil else {
            events(.stopped)
            return
        }
        host.cancel()
        logger.info("AudioBanner: host playing from \(from) to \(to), each ayah \(verseRuns) times")
        let preferences = AudioPreferences.shared
        play(
            from: from,
            to: to,
            verseRuns: .finite(max(1, verseRuns)),
            listRuns: .finite(1),
            verseDelay: preferences.verseDelay,
            repetitionDelay: preferences.repetitionDelay,
            byHost: true
        )
        host.begin { event in
            if let hostEvent = event.hostEvent {
                events(hostEvent)
            }
        }
    }

    /// My Stream's Learn with the teacher: plays `from` to `to` `times` times, each ayah once, with the reciter whose
    /// folder (`Reciter.directory`) is `reciterPath`, without changing the picked reciter, the recent reciters or the
    /// saved repeats. It streams or downloads by the reader's rules and asks its own off Wi-Fi question; the range's
    /// last ayah ends at the end of its last word when the teacher's timing database has word timings. False when no
    /// reciter has that path. A play asked for before the reciters load starts once they have. `events` hears this play
    /// until it ends, and nothing after; the host's `stopHostPlayback()` or its next play ends it quietly. With
    /// `allowingDownload` the reader agreed to the download already, so it isn't asked about off Wi-Fi.
    @discardableResult
    public func playForTeacher(
        reciterPath: String,
        from: AyahNumber,
        to: AyahNumber,
        times: Int,
        allowingDownload: Bool = false,
        events: @escaping @MainActor (AudioBannerLessonEvent) -> Void
    ) -> Bool {
        guard let teacher = teacher(at: reciterPath) else {
            return false
        }
        guard hasStarted else {
            host.pending = { [weak self] in
                self?.playForTeacher(
                    reciterPath: reciterPath, from: from, to: to, times: times, allowingDownload: allowingDownload, events: events
                )
            }
            return true
        }
        host.pending = nil
        host.cancel()
        logger.info("AudioBanner: teacher \(reciterPath) playing from \(from) to \(to), \(times) times")
        play(
            from: from,
            to: to,
            verseRuns: .finite(1),
            listRuns: .finite(max(1, times)),
            verseDelay: .none,
            repetitionDelay: .none,
            teacher: teacher,
            byHost: true,
            asksOffWiFi: !allowingDownload
        )
        host.begin(events)
        return true
    }

    /// One reading of ayahs `from...to` of `sura` by the reciter at `reciterPath`, in milliseconds, from its timing
    /// database when it is on the phone; zero when unknown. Begin is the start of `from`; end is the stop of `to`, else
    /// the start of the next ayah, else the sura's end.
    public func teacherSpanMilliseconds(reciterPath: String, sura: Int, from: Int, to: Int) async -> Int {
        guard let teacher = teacher(at: reciterPath) else {
            return 0
        }
        return await ReciterTimingRetriever().teacherSpanMilliseconds(for: teacher, sura: sura, from: from, to: to)
    }

    /// The ayahs of `sura` the reciter at `reciterPath` reads together with the next one, from its timing database when
    /// it is on the phone.
    public func teacherJoinedAyahs(reciterPath: String, sura: Int) async -> Set<Int> {
        guard let teacher = teacher(at: reciterPath) else {
            return []
        }
        return await ReciterTimingRetriever().joinedAyahs(for: teacher, sura: sura)
    }

    /// The sura file a play by the reciter at `reciterPath` would download first; nil when it is on the phone, streamed
    /// or not one file.
    public func teacherDownloadURL(reciterPath: String, sura: Sura) -> URL? {
        guard !AudioPreferences.shared.streamingEnabled, let teacher = teacher(at: reciterPath), case .gapless = teacher.audioType else {
            return nil
        }
        let file = teacher.localURL(sura: sura).url
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size]) as? Int ?? 0
        return size > 0 ? nil : teacher.remoteURL(sura: sura)
    }

    /// While set, the bar shows this name as the reciter, as a lesson shows its teacher; nil shows the picked
    /// reciter again. Display only: nothing is selected or saved.
    public var displayedReciterName: String? {
        get { shownReciterName }
        set { shownReciterName = newValue }
    }

    /// Asked when the bar's Play is pressed; true when the host took it, as a lesson hearing the teacher again.
    public var swallowsBannerPlay: (@MainActor () -> Bool)?

    /// The reader started a play of its own (the bar's Play, an ayah's play, Read & listen, the lock screen): a lesson
    /// is over. Not told for the host's own plays.
    public var onReaderPlayback: (@MainActor () -> Void)?

    /// Pauses a recitation that plays; the host hears `.paused`.
    public func pauseRecitation() {
        if case .playing = playingState {
            pause()
        }
    }

    /// Carries on a paused recitation; the host hears `.resumed`.
    public func resumeRecitation() {
        if case .paused = playingState {
            resume()
        }
    }

    /// Stops the host's play wherever it is, downloading or asking to download too, and tells it nothing more.
    public func stopHostPlayback() {
        guard host.isActive || host.pending != nil else {
            return
        }
        host.cancel()
        switch playingState {
        case .playing, .paused:
            stop()
        case .confirmingDownload:
            playAllowingDownload = nil
            playbackEnded()
        case .stopped, .downloading:
            break
        }
    }

    public var hostAudioPublisher: AnyPublisher<AudioBannerHostAudio, Never> {
        $playingState.map(\.hostAudio).removeDuplicates().eraseToAnyPublisher()
    }

    public var isRecitingPublisher: AnyPublisher<Bool, Never> {
        $playingState
            .map { if case .playing = $0 { true } else { false } }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    /// quran_android's Home Read & listen: once the reader is up, Play the open page once, streamed so
    /// nothing waits on a download. Asking where to start drops the streaming, as Android does.
    public func playOnOpen() {
        playsOnOpen = true
        if hasStarted {
            schedulePlayOnOpen()
        }
    }

    // MARK: Internal

    weak var listener: AudioBannerListener?

    @Published var error: Error?
    @Published var toast: (message: MultipartText, action: ToastAction?)?
    @Published var modalRequest: ModalPresentationRequest?

    var audioOptionsSummary: AudioOptionsSummary {
        if case .stopped = playingState {
            return AudioOptionsSummary(
                verseRuns: AudioPreferences.shared.verseRuns,
                rangeRuns: AudioPreferences.shared.listRuns
            )
        }
        return AudioOptionsSummary(verseRuns: verseRuns, rangeRuns: listRuns)
    }

    var audioBannerState: AudioBannerState {
        let reciter = shownReciterName ?? selectedReciter?.localizedName ?? ""
        return switch playingState {
        case .playing: .playing(paused: false, reciter: reciter, nowPlaying: nowPlaying)
        case .paused: .playing(paused: true, reciter: reciter, nowPlaying: nowPlaying)
        case .stopped: .readyToPlay(reciter: reciter)
        case .downloading(let progress): .downloading(progress: progress)
        case .confirmingDownload: .confirmingDownload
        }
    }

    var nowPlaying: MultipartText? {
        playingAyah.map(AudioBarNowPlaying.text(for:))
    }

    func start() async {
        remoteCommandsHandler?.startListeningToPlayCommand()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidBecomeActive),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(somethingElsePlays),
            name: .quranRecitationShouldStop,
            object: nil
        )

        let launch = host.latestPlay
        reciters = await reciterRetreiver.getReciters()
        logger.info("AudioBanner: reciters loaded")

        let runningDownloads = await downloader.runningAudioDownloads()
        logger.info("AudioBanner: loaded runningAudioDownloads count: \(runningDownloads.count)")

        if runningDownloads.isEmpty {
            if launch == host.latestPlay {
                playingState = .stopped
            }
        } else {
            cancellableTasks.insert(
                Task {
                    await observe(runningDownloads, play: launch)
                }.asCancellableTask()
            )
        }
        hasStarted = true
        if playsOnOpen {
            schedulePlayOnOpen()
        }
        if let pending = host.pending {
            host.pending = nil
            pending()
        }
    }

    // MARK: Private

    private static let playbackStartOwner = "playback_start"
    /// My Stream's Android plays every recitation at its own pace, with no speed control.
    private let playbackRate: Float = 1

    private var audioRange: AudioRange?
    /// May differ from the selected reciter: quran_android's bar takes a new reciter for the next play.
    private var playingReciter: Reciter?
    @Published private var playingAyah: AyahNumber?
    @Published private var shownReciterName: String?
    /// The play under way is a lesson's teacher: the toasts about it would only crowd the lesson's own card.
    private var playsForTeacher = false
    /// The player was last given remote files.
    private var playsStreaming = false

    private let analytics: AnalyticsLibrary
    private let reciterRetreiver: ReciterDataRetriever
    private let recentRecitersService: RecentRecitersService
    private let preferences = ReciterPreferences.shared
    private let lastAyahFinder: LastAyahFinder = PreferencesLastAyahFinder.shared
    private let audioPlayer: QuranAudioPlayer
    private let downloader: QuranAudioDownloader
    private var remoteCommandsHandler: RemoteCommandsHandler?
    private let reciterListBuilder: ReciterListBuilder
    private let advancedAudioOptionsBuilder: AdvancedAudioOptionsBuilder
    private let networkConnection: NetworkConnection
    /// The play waiting for the user to allow downloading off Wi-Fi.
    private var playAllowingDownload: (() -> Void)?
    private let host = AudioBannerHostPlayback()

    @Published private var verseRuns: Runs = AudioPreferences.shared.verseRuns
    @Published private var listRuns: Runs = AudioPreferences.shared.listRuns
    private var verseDelay: VerseDelay = AudioPreferences.shared.verseDelay
    private var repetitionDelay: RepetitionDelay = AudioPreferences.shared.repetitionDelay
    private var reciters: [Reciter] = []
    private var hasStarted = false
    private var playsOnOpen = false
    private var cancellableTasks: Set<CancellableTask> = []

    @Published private var playingState: PlaybackState = .stopped {
        didSet {
            crashContext.setAudioState(playingState.crashContextValue)
            logger.info("AudioBanner: playingState updated to \(playingState) - reciter: \(String(describing: selectedReciter?.id))")
            if case .stopped = playingState {
                onPlayingStateStopped()
            }
            switch (oldValue, playingState) {
            case (.playing, .paused): host.send(.paused)
            case (.paused, .playing): host.send(.resumed)
            default: break
            }
        }
    }

    private var selectedReciter: Reciter? {
        let storedSelectedReciterId = preferences.lastSelectedReciterId
        let selectedReciter = reciters.first { $0.id == storedSelectedReciterId }
        if selectedReciter == nil {
            let firstReciter = reciters.first
            logger.error("AudioBanner: couldn't find reciter \(storedSelectedReciterId) using \(String(describing: firstReciter?.id)) instead")
            return firstReciter
        }
        return selectedReciter
    }

    private func onPlayingStateStopped() {
        if let selectedReciter {
            crashContext.setAudioReciter(id: selectedReciter.id)
        } else {
            crashContext.setAudioReciter(id: nil)
        }
        listener?.highlightReadingAyah(nil)

        remoteCommandsHandler?.stopListening()
        remoteCommandsHandler?.startListeningToPlayCommand()
    }

    @objc
    private func applicationDidBecomeActive() {
        // re-assign playingState to update UI
        let tempPlayingState = playingState
        playingState = tempPlayingState
    }

    private func selectReciter(_ reciter: Reciter) {
        preferences.lastSelectedReciterId = reciter.id
    }

    // MARK: - Playback Controls

    private func schedulePlayOnOpen() {
        playsOnOpen = false
        cancellableTasks.task { [weak self] in
            // Android's delay, which also lets the reader finish appearing before a sheet can show.
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self, case .stopped = playingState else {
                return
            }
            logger.info("AudioBanner: playing the page the reader opened on")
            playCurrentPageOrAskWhere(forcingStream: true)
        }
    }

    private func playStartingCurrentPage(forcingStream: Bool = false) {
        guard let currentPage = listener?.visiblePages.min() else { return }
        logger.info("AudioBanner: Play starting page \(currentPage)")

        // start downloading & playing
        analytics.playFrom(menu: false)
        play(
            from: currentPage.firstVerse,
            to: nil,
            verseRuns: AudioPreferences.shared.verseRuns,
            listRuns: AudioPreferences.shared.listRuns,
            verseDelay: AudioPreferences.shared.verseDelay,
            repetitionDelay: AudioPreferences.shared.repetitionDelay,
            forcingStream: forcingStream
        )
    }

    /// quran_android asks where to start when the page holds more than one place to begin.
    private func playCurrentPageOrAskWhere(forcingStream: Bool = false) {
        guard let page = listener?.visiblePages.min() else { return }
        let choices = PlaybackStart.choices(on: page, lastRange: AudioPreferences.shared.lastPlaybackRange(in: page.quran))
        guard !choices.isEmpty else {
            playStartingCurrentPage(forcingStream: forcingStream)
            return
        }
        logger.info("AudioBanner: asking where to start playing page \(page)")
        let chooser = PlaybackStartChooserBuilder().build(
            reciter: selectedReciter?.localizedName ?? "",
            choices: choices,
            choose: { [weak self] in self?.play(from: $0) },
            close: { [weak self] in self?.modalRequest = .dismiss(owner: Self.playbackStartOwner) }
        )
        modalRequest = .present(chooser, owner: Self.playbackStartOwner, kind: "sheet")
    }

    private func setAudioRangeForCurrentPage() {
        guard let currentPage = listener?.visiblePages.min() else { return }
        let from = currentPage.firstVerse
        let end = lastAyahFinder.findLastAyah(startAyah: from)
        audioRange = (start: from, end: end)
    }

    private func play(
        from: AyahNumber,
        to: AyahNumber?,
        verseRuns: Runs,
        listRuns: Runs,
        verseDelay: VerseDelay,
        repetitionDelay: RepetitionDelay,
        forcingStream: Bool = false,
        teacher: Reciter? = nil,
        byHost: Bool = false,
        downloadsOffWiFi: Bool = false,
        asksOffWiFi: Bool = true
    ) {
        // Allowing the download off Wi-Fi plays the same request again, which carries on the host's play.
        if !downloadsOffWiFi {
            if !byHost {
                onReaderPlayback?()
            }
            host.end(.stopped)
        }
        guard let reciter = teacher ?? selectedReciter else {
            return
        }
        playAllowingDownload = nil
        host.stopping { audioPlayer.stopAudio() }
        let number = host.newPlay()
        // An earlier play's download or question leaves the bar with it; the download goes on.
        switch playingState {
        // Allowing the download carries the same play on, so its question stays until it starts.
        case .downloading, .confirmingDownload:
            if !downloadsOffWiFi {
                playbackEnded()
            }
        case .playing, .paused, .stopped: break
        }
        let generation = host.generation
        let end = to ?? lastAyahFinder.findLastAyah(startAyah: from)
        audioRange = (start: from, end: end)
        playingReciter = reciter
        playsForTeacher = teacher != nil
        self.verseRuns = verseRuns
        self.listRuns = listRuns
        self.verseDelay = verseDelay
        self.repetitionDelay = repetitionDelay

        if teacher == nil {
            recentRecitersService.updateRecentRecitersList(reciter)
        }

        let replayAllowingDownload: () -> Void = { [weak self] in
            self?.play(
                from: from, to: to, verseRuns: verseRuns, listRuns: listRuns,
                verseDelay: verseDelay, repetitionDelay: repetitionDelay, forcingStream: forcingStream,
                teacher: teacher, byHost: byHost, downloadsOffWiFi: true
            )
        }

        let isLatest: @MainActor () -> Bool = { [weak self] in self?.host.latestPlay == number }
        cancellableTasks.task { [weak self] in
            var downloading = false
            do {
                var streaming = AudioPreferences.shared.streamingEnabled
                if forcingStream, !streaming {
                    // As on Android, audio already on the device plays from it.
                    let downloaded = await self?.downloader.downloaded(reciter: reciter, from: from, to: end) ?? true
                    streaming = !downloaded
                }
                guard isLatest() else {
                    return
                }

                if streaming {
                    // For gapless streaming, the timing database must still be available locally.
                    if case .gapless = reciter.audioType {
                        let dbReady = self?.downloader.databaseDownloaded(reciter: reciter) ?? true
                        logger.info("AudioBanner: streaming gapless – database ready? \(dbReady)")
                        if !dbReady {
                            guard await self?.mayDownload(
                                offWiFi: downloadsOffWiFi || !asksOffWiFi, play: number, generation: generation, orAskThen: replayAllowingDownload
                            ) == true else {
                                return
                            }
                            self?.playingState = .downloading(progress: 0)
                            self?.host.send(.downloading)
                            downloading = true
                            let download = try await self?.downloader.downloadDatabase(reciter: reciter)
                            guard let download else {
                                logger.info("AudioBanner: couldn't create database download request")
                                return
                            }
                            await self?.observe([download], play: number)
                            // Throws when the download failed or was cancelled.
                            for try await _ in download.progress { }
                            logger.info("AudioBanner: database download completed")
                        }
                    }
                } else {
                    let downloaded = await self?.downloader.downloaded(reciter: reciter, from: from, to: end) ?? true
                    logger.info("AudioBanner: reciter downloaded? \(downloaded)")
                    if !downloaded {
                        guard await self?.mayDownload(
                            offWiFi: downloadsOffWiFi || !asksOffWiFi, play: number, generation: generation, orAskThen: replayAllowingDownload
                        ) == true else {
                            return
                        }
                        self?.startDownloading()
                        downloading = true
                        let download = try await self?.downloader.download(from: from, to: end, reciter: reciter)
                        guard let download else {
                            logger.info("AudioBanner: couldn't create a download request")
                            return
                        }

                        await self?.observe([download], play: number)

                        for try await _ in download.progress { }

                        logger.info("AudioBanner: download completed")
                    }
                }

                guard let self, isLatest(), host.generation == generation else {
                    return
                }

                playsStreaming = streaming
                let played = try await audioPlayer.play(
                    reciter: reciter,
                    rate: playbackRate,
                    from: from, to: end,
                    verseRuns: verseRuns, listRuns: listRuns,
                    verseDelay: verseDelay,
                    repetitionDelay: repetitionDelay,
                    streaming: streaming,
                    teaching: teacher != nil,
                    stillWanted: { isLatest() && self.host.generation == generation }
                )
                if played {
                    playingStarted()
                }
            } catch {
                guard let self, isLatest() else {
                    return
                }
                // The host stopped this play, so its failure is nobody's news.
                guard host.generation == generation else {
                    playbackEnded()
                    return
                }
                playbackFailed(error, whileDownloading: downloading)
            }
        }
    }

    private func teacher(at path: String) -> Reciter? {
        let known = reciters.isEmpty ? reciterRetreiver.recitersNow() : reciters
        return known.first { $0.directory == path }
    }

    @objc
    private func somethingElsePlays() {
        stopRecitation()
    }

    private func togglePlayPause() {
        switch playingState {
        case .playing: pause()
        case .paused: resume()
        default:
            logger.error("Invalid playingState \(playingState) found while trying to pause/resume playback")
        }
    }

    private func pause() {
        playingState = .paused
        audioPlayer.pauseAudio()
    }

    private func resume() {
        playingState = .playing
        audioPlayer.resumeAudio()
    }

    /// Stepping past either end of the range stops it, which is not the range ending.
    private func stepForward() {
        host.stopping { audioPlayer.stepForward() }
    }

    private func stepBackward() {
        host.stopping { audioPlayer.stepBackward() }
    }

    private func stop() {
        playAllowingDownload = nil
        audioRange = nil
        host.stopping { audioPlayer.stopAudio() }
    }

    // MARK: - Downloading

    /// quran_android asks before downloading off Wi-Fi, then plays the request again once the user agrees. A play
    /// the host stopped meanwhile downloads nothing.
    private func mayDownload(
        offWiFi allowed: Bool,
        play: Int,
        generation: Int,
        orAskThen playAllowingDownload: @escaping () -> Void
    ) async -> Bool {
        let isWanted: () -> Bool = { self.host.latestPlay == play && self.host.generation == generation }
        guard isWanted() else {
            return false
        }
        if allowed {
            return true
        }
        let onWiFi = await networkConnection.isOnWiFi()
        guard isWanted() else {
            return false
        }
        if onWiFi {
            return true
        }
        logger.info("AudioBanner: asking before downloading off Wi-Fi")
        self.playAllowingDownload = playAllowingDownload
        playingState = .confirmingDownload
        host.send(.askingToDownload)
        return false
    }

    private func observe(_ downloads: [DownloadBatchResponse], play: Int) async {
        await updateDownloadProgress(play: play)
        await withTaskGroup(of: Void.self) { group in
            for download in downloads {
                group.addTask { [weak self] in
                    do {
                        for try await _ in download.progress {
                            if let self {
                                await updateDownloadProgress(play: play)
                            }
                        }
                    } catch {
                        // Ignore errors
                    }
                }
            }
        }
        if host.latestPlay == play {
            playbackEnded()
        }
    }

    // MARK: - Audio Interactor Delegate

    private func setUpAudioPlayerActions() {
        let actions = QuranAudioPlayerActions(
            playbackEnded: { [weak self] in self?.audioPlaybackEnded() },
            playbackPaused: { [weak self] in self?.playbackPaused() },
            playbackResumed: { [weak self] in self?.playbackResumed() },
            playing: { [weak self] in self?.playing(ayah: $0, timesPlayed: $1) },
            playbackFailed: { [weak self] in self?.playerFailed() }
        )
        audioPlayer.setActions(actions)
    }

    private func playbackPaused() {
        logger.info("AudioBanner: playback paused")
        updatePlayingState(to: .paused)
    }

    private func playbackResumed() {
        logger.info("AudioBanner: playback resumed")
        playingState = .playing
    }

    private func playing(ayah: AyahNumber, timesPlayed: Int) {
        logger.info("AudioBanner: playing verse \(ayah.nonLocalizedDescription)")
        crashContext.setPlayingAyah(sura: ayah.sura.suraNumber, ayah: ayah.ayah)
        playingAyah = ayah
        listener?.highlightReadingAyah(ayah)
        host.send(.playing(ayah, timesPlayed: timesPlayed))
    }

    /// The player stopped, not a download ending.
    private func audioPlaybackEnded() {
        let end: AudioBannerLessonEvent = host.stopsByRequest ? .stopped : .rangeEnded
        playbackEnded()
        host.end(end)
    }

    // MARK: - State changes

    private func updatePlayingState(to playingState: PlaybackState) {
        self.playingState = playingState
    }

    private func playbackEnded() {
        logger.info("AudioBanner: onPlaybackOrDownloadingCompleted")

        crashContext.clearPlayingAyah()
        playingAyah = nil
        playingState = .stopped
    }

    private func startDownloading() {
        logger.info("AudioBanner: will start downloading")
        playingState = .downloading(progress: 0)
        host.send(.downloading)

        guard !playsForTeacher, let audioRange else {
            return
        }
        let message = audioMessage("audio.downloading.message", audioRange: audioRange)
        toast = (message, action: nil)
    }

    private func updateDownloadProgress(play: Int) async {
        let downloads = await downloader.runningAudioDownloads()
        guard host.latestPlay == play else {
            return
        }
        let progress = downloads.map(\.currentProgress.progress).reduce(0, +)
        playingState = .downloading(progress: progress / Double(downloads.count))
    }

    private func playingStarted() {
        logger.info("AudioBanner: playing started")
        cancellableTasks = []
        remoteCommandsHandler?.startListening()
        playingState = .playing

        guard !playsForTeacher, let audioRange else {
            return
        }

        let message = audioMessage("audio.playing.message", audioRange: audioRange)
        toast = (message, action: ToastAction(title: l("audio.playing.action.modify")) { [weak self] in
            self?.showAdvancedAudioOptions()
        })
    }

    private func playbackFailed(_ error: Error, whileDownloading: Bool) {
        logger.info("AudioBanner: failed to playing audio. \(error)")
        self.error = error
        playbackEnded()
        host.end(whileDownloading ? .downloadFailed : .playFailed)
    }

    /// A file could not be played. A local one was deleted, so the next play downloads it again, and nothing is shown.
    /// A stream that fails is said here, except for a lesson, whose card says it.
    private func playerFailed() {
        logger.error("AudioBanner: a file could not be played")
        playbackEnded()
        host.end(.playFailed)
        if playsStreaming, !playsForTeacher {
            error = NetworkError.notConnectedToInternet
        }
    }

    private func audioMessage(_ format: String, audioRange: AudioRange) -> MultipartText {
        let start: MultipartText = "\(ayah: audioRange.start)"
        let end: MultipartText = "\(ayah: audioRange.end)"
        return MultipartText.localizedFormat(format, start, end)
    }
}

extension AudioBannerViewModel {
    func playFromBanner() {
        logger.info("AudioBanner: play button tapped. State: \(playingState)")
        if swallowsBannerPlay?() == true {
            return
        }
        playCurrentPageOrAskWhere()
    }

    /// Plays from what the user chose in the sheet asking where to start.
    func play(from start: PlaybackStart) {
        logger.info("AudioBanner: chose to start playing from \(start)")
        modalRequest = .dismiss(owner: Self.playbackStartOwner)
        analytics.playFrom(menu: false)
        let preferences = AudioPreferences.shared
        let (from, to, verseRuns, listRuns): (AyahNumber, AyahNumber?, Runs, Runs) = switch start {
        case .lastRange(let range): (range.start, range.end, range.verseRuns, range.listRuns)
        case .page(let page): (page.firstVerse, nil, preferences.verseRuns, preferences.listRuns)
        case .sura(let sura): (sura.firstVerse, nil, preferences.verseRuns, preferences.listRuns)
        }
        play(
            from: from, to: to, verseRuns: verseRuns, listRuns: listRuns,
            verseDelay: preferences.verseDelay, repetitionDelay: preferences.repetitionDelay
        )
    }

    func pauseFromBanner() {
        logger.info("AudioBanner: pause button tapped. State: \(playingState)")
        pause()
    }

    func resumeFromBanner() {
        logger.info("AudioBanner: resume button tapped. State: \(playingState)")
        resume()
    }

    func stopFromBanner() {
        logger.info("AudioBanner: stop button tapped. State: \(playingState)")
        stop()
    }

    func forwardFromBanner() {
        logger.info("AudioBanner: step forward button tapped. State: \(playingState)")
        stepForward()
    }

    func backwardFromBanner() {
        logger.info("AudioBanner: step backward button tapped. State: \(playingState)")
        stepBackward()
    }

    /// Changes only the playing recitation, as quran_android's audio bar does, so the saved repeats stay.
    func cycleRepeatFromBanner() {
        let runs = verseRuns.nextAudioBarRepeat
        logger.info("AudioBanner: repeat button tapped, verse runs \(runs). State: \(playingState)")
        verseRuns = runs
        audioPlayer.setVerseRuns(runs)
    }

    func acceptDownloadFromBanner() {
        logger.info("AudioBanner: accept download tapped. State: \(playingState)")
        let play = playAllowingDownload
        playAllowingDownload = nil
        play?()
    }

    func declineDownloadFromBanner() {
        logger.info("AudioBanner: decline download tapped. State: \(playingState)")
        playAllowingDownload = nil
        playbackEnded()
        host.end(.downloadFailed)
    }

    func cancelDownload() async {
        logger.info("AudioBanner: cancel download tapped. State: \(playingState)")
        let number = host.newPlay()
        await downloader.cancelAllAudioDownloads()
        guard host.latestPlay == number else {
            return
        }
        playbackEnded()
        host.end(.downloadFailed)
    }
}

extension AudioBannerViewModel {
    private func setUpRemoteCommandHandler() {
        let remoteActions = RemoteCommandActions(
            play: { [weak self] in self?.handlePlayCommand() },
            pause: { [weak self] in self?.handlePauseCommand() },
            togglePlayPause: { [weak self] in self?.handleTogglePlayPauseCommand() },
            nextTrack: { [weak self] in self?.handleNextTrackCommand() },
            previousTrack: { [weak self] in self?.handlePreviousTrackCommand() }
        )
        remoteCommandsHandler = RemoteCommandsHandler(center: .shared(), actions: remoteActions)
    }

    private func handlePlayCommand() {
        logger.info("AudioBanner: play command fired. State: \(playingState)")
        switch playingState {
        case .stopped: playStartingCurrentPage()
        case .paused, .playing: resume()
        case .downloading, .confirmingDownload: break
        }
    }

    private func handlePauseCommand() {
        logger.info("AudioBanner: pause command fired. State: \(playingState)")
        pause()
    }

    private func handleTogglePlayPauseCommand() {
        logger.info("AudioBanner: toggle play/pause command fired. State: \(playingState)")
        togglePlayPause()
    }

    private func handleNextTrackCommand() {
        logger.info("AudioBanner: step forward command fired. State: \(playingState)")
        stepForward()
    }

    private func handlePreviousTrackCommand() {
        logger.info("AudioBanner: step backward command fired. State: \(playingState)")
        stepBackward()
    }
}

extension AudioBannerViewModel: ReciterListListener {
    func presentReciterList() {
        logger.info("AudioBanner: reciters button tapped. State: \(playingState)")
        modalRequest = .present(
            reciterListBuilder.build(withListener: self, standalone: true),
            owner: "reciter_list",
            kind: "sheet"
        )
    }

    /// As on quran_android, a reciter picked while playing takes over at the next play.
    public func onSelectedReciterChanged(to reciter: Reciter) {
        logger.info("AudioBanner: onSelectedReciterChanged to \(reciter.id)")
        selectReciter(reciter)
        if case .stopped = playingState {
            playingState = .stopped
        } else {
            objectWillChange.send()
        }
    }
}

extension AudioBannerViewModel: AdvancedAudioOptionsListener {
    private var advancedAudioOptions: AdvancedAudioOptions? {
        guard let audioRange, let selectedReciter else {
            return nil
        }
        return AdvancedAudioOptions(
            reciter: selectedReciter,
            start: audioRange.start,
            end: audioRange.end,
            verseRuns: verseRuns,
            listRuns: listRuns,
            verseDelay: verseDelay,
            repetitionDelay: repetitionDelay
        )
    }

    func showAdvancedAudioOptions() {
        logger.info("AudioBanner: more button tapped. State: \(playingState)")
        guard let options = audioOptionsToShow() else {
            crashContext.setAdvancedAudioOptionsPhase("unavailable")
            logger.info("AudioBanner: showAdvancedAudioOptions couldn't construct advanced audio options")
            return
        }
        crashContext.setAdvancedAudioOptionsPhase("presentation_requested")
        modalRequest = .present(
            advancedAudioOptionsBuilder.build(withListener: self, options: options),
            owner: "advanced_audio_options",
            kind: "sheet"
        )
    }

    /// What quran_android's audio panel shows: the remembered range with its repeats when it covers the page
    /// being played, or read while stopped; otherwise what is playing, or the page.
    func audioOptionsToShow() -> AdvancedAudioOptions? {
        guard let selectedReciter else {
            return nil
        }
        let preferences = AudioPreferences.shared
        var stopped = false
        if case .stopped = playingState {
            stopped = true
        }
        let page = stopped ? listener?.visiblePages.min() : (playingAyah ?? audioRange?.start)?.page
        let lastRange = page.flatMap { preferences.lastPlaybackRange(in: $0.quran) }
        if let page, let range = PlaybackStart.rememberedRange(covering: page, lastRange: lastRange) {
            return AdvancedAudioOptions(
                reciter: selectedReciter,
                start: range.start,
                end: range.end,
                verseRuns: range.verseRuns,
                listRuns: range.listRuns,
                verseDelay: stopped ? preferences.verseDelay : verseDelay,
                repetitionDelay: stopped ? preferences.repetitionDelay : repetitionDelay
            )
        }
        guard stopped else {
            return advancedAudioOptions
        }
        setAudioRangeForCurrentPage()
        guard let audioRange else {
            return nil
        }
        return AdvancedAudioOptions(
            reciter: selectedReciter,
            start: audioRange.start,
            end: audioRange.end,
            verseRuns: preferences.verseRuns,
            listRuns: preferences.listRuns,
            verseDelay: preferences.verseDelay,
            repetitionDelay: preferences.repetitionDelay
        )
    }

    public func updateAudioOptions(to newOptions: AdvancedAudioOptions) {
        crashContext.setAdvancedAudioOptionsPhase("applying")
        logger.info("AudioBanner: playing advanced audio options \(newOptions)")
        selectReciter(newOptions.reciter)
        AudioPreferences.shared.verseDelay = newOptions.verseDelay
        AudioPreferences.shared.repetitionDelay = newOptions.repetitionDelay
        AudioPreferences.shared.verseRuns = newOptions.verseRuns
        AudioPreferences.shared.listRuns = newOptions.listRuns
        // Only a range played from here is remembered, so playing a page never replaces it.
        AudioPreferences.shared.saveLastPlaybackRange(LastPlaybackRange(
            start: newOptions.start,
            end: newOptions.end,
            verseRuns: newOptions.verseRuns,
            listRuns: newOptions.listRuns
        ))
        if isPlaying(newOptions) {
            // As quran_android's panel does for the range it plays: change its repeats, keep its place.
            logger.info("AudioBanner: updating the playing range's repeats in place")
            verseRuns = newOptions.verseRuns
            listRuns = newOptions.listRuns
            verseDelay = newOptions.verseDelay
            repetitionDelay = newOptions.repetitionDelay
            audioPlayer.setRepeats(
                verseRuns: newOptions.verseRuns,
                listRuns: newOptions.listRuns,
                verseDelay: newOptions.verseDelay,
                repetitionDelay: newOptions.repetitionDelay
            )
            crashContext.setAdvancedAudioOptionsPhase("applied")
            return
        }
        play(
            from: newOptions.start,
            to: newOptions.end,
            verseRuns: newOptions.verseRuns,
            listRuns: newOptions.listRuns,
            verseDelay: newOptions.verseDelay,
            repetitionDelay: newOptions.repetitionDelay
        )
        crashContext.setAdvancedAudioOptionsPhase("applied")
    }

    private func isPlaying(_ options: AdvancedAudioOptions) -> Bool {
        switch playingState {
        case .playing, .paused: break
        case .stopped, .downloading, .confirmingDownload: return false
        }
        guard let audioRange, let playingReciter else {
            return false
        }
        return audioRange.start == options.start && audioRange.end == options.end && playingReciter.id == options.reciter.id
    }

    public func dismissAudioOptions() {
        logger.info("AudioBanner: dismiss advanced audio options")
        crashContext.setAdvancedAudioOptionsPhase("dismiss_requested")
        modalRequest = .dismiss(owner: "advanced_audio_options")
    }
}

private extension AnalyticsLibrary {
    func playFrom(menu: Bool) {
        logEvent("PlayAudioFrom", value: menu ? "Menu" : "AudioBar")
    }
}
