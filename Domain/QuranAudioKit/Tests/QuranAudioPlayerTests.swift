//
//  QuranAudioPlayerTests.swift
//
//
//  Created by Mohamed Afifi on 2022-02-08.
//

import AVFoundation
import MediaPlayer
import QuranAudio
import QuranKit
import SnapshotTesting
import XCTest
@testable import QueuePlayer
@testable import QuranAudioKit

class QuranAudioPlayerTests: XCTestCase {
    // MARK: Internal

    @MainActor
    override func setUp() async throws {
        queuePlayer = QueuePlayerFake()
        delegate = QuranAudioPlayerDelegateClosures()

        player = QuranAudioPlayer(player: queuePlayer)
        player.setActions(delegate.makeActions())
    }

    @MainActor
    override func tearDownWithError() throws {
        Reciter.cleanUpAudio()
    }

    func testPlayingDownloadedGaplessReciter1FullSura() async throws {
        try await runDownloadedGaplessTestCase(
            from: suras[0].firstVerse,
            to: suras[0].lastVerse,
            files: ["001.mp3"]
        )
    }

    func testPlayingDownloadedGaplessReciter1SuraEndsEarly() async throws {
        try await runDownloadedGaplessTestCase(
            from: suras[0].verses[1],
            to: suras[0].verses[4],
            files: ["001.mp3"]
        )
    }

    func testPlayingDownloadedGaplessReciter3FullSura() async throws {
        try await runDownloadedGaplessTestCase(
            from: suras[111].firstVerse,
            to: suras[113].lastVerse,
            files: ["112.mp3",
                    "113.mp3",
                    "114.mp3"]
        )
    }

    func testPlayingDownloadedGaplessReciter2Suras1stSuraHasEndTimestamp() async throws {
        try await runDownloadedGaplessTestCase(
            from: suras[76].verses[48],
            to: suras[77].verses[2],
            files: ["077.mp3",
                    "078.mp3"]
        )
    }

    func testPlayingDownloadedGaplessReciter1SurasHasEndTimestamp() async throws {
        try await runDownloadedGaplessTestCase(
            from: suras[76].verses[48],
            to: suras[76].lastVerse,
            files: ["077.mp3"]
        )
    }

    func testPlayingDownloadedGaplessReciter1SurasHasEndTimestampStopBeforeEnd() async throws {
        try await runDownloadedGaplessTestCase(
            from: suras[76].verses[48],
            to: suras[76].verses[48],
            files: ["077.mp3"]
        )
    }

    func testPlayingDownloadedGappedReciter1FullSura() async throws {
        try await runDownloadedGappedTestCase(
            from: suras[0].firstVerse,
            to: suras[0].lastVerse,
            files: [
                "001001.mp3",
                "001002.mp3",
                "001003.mp3",
                "001004.mp3",
                "001005.mp3",
                "001006.mp3",
                "001007.mp3",
            ]
        )
    }

    func testPlayingDownloadedGappedReciter1SuraEndsEarly() async throws {
        try await runDownloadedGappedTestCase(
            from: suras[0].verses[1],
            to: suras[0].verses[4],
            files: [
                "001001.mp3", // always downloads besmAllah
                "001002.mp3",
                "001003.mp3",
                "001004.mp3",
                "001005.mp3",
            ]
        )
    }

    func testPlayingDownloadedGappedReciter3FullSura() async throws {
        try await runDownloadedGappedTestCase(
            from: suras[111].firstVerse,
            to: suras[113].lastVerse,
            files: [
                "001001.mp3", // always downloads besmAllah
                "112001.mp3",
                "112002.mp3",
                "112003.mp3",
                "112004.mp3",
                "113001.mp3",
                "113002.mp3",
                "113003.mp3",
                "113004.mp3",
                "113005.mp3",
                "114001.mp3",
                "114002.mp3",
                "114003.mp3",
                "114004.mp3",
                "114005.mp3",
                "114006.mp3",
            ]
        )
    }

    func testPlayingDownloadedGappedReciterAtTawbah() async throws {
        try await runDownloadedGappedTestCase(
            from: suras[8].verses[0],
            to: suras[8].verses[2],
            files: [
                "001001.mp3", // always downloads besmAllah
                "009001.mp3",
                "009002.mp3",
                "009003.mp3",
            ]
        )
    }

    @MainActor
    func testAudioPlaybackControls() async throws {
        for i in 0 ..< 2 {
            // play
            try await runDownloadedTestCase(gapless: i == 0)

            XCTAssertEqual(queuePlayer.location, 0)

            // step forward
            player.stepForward()
            XCTAssertEqual(queuePlayer.state.isPlaying, true)
            XCTAssertEqual(queuePlayer.location, 1)

            // pause
            player.pauseAudio()
            XCTAssertEqual(queuePlayer.state.isPaused, true)
            XCTAssertEqual(queuePlayer.location, 1)

            // resume
            player.resumeAudio()
            XCTAssertEqual(queuePlayer.state.isPlaying, true)
            XCTAssertEqual(queuePlayer.location, 1)

            // step backward
            player.stepBackward()
            XCTAssertEqual(queuePlayer.state.isPlaying, true)
            XCTAssertEqual(queuePlayer.location, 0)

            // stop
            player.stopAudio()
            XCTAssertEqual(queuePlayer.state.isStopped, true)
            XCTAssertEqual(queuePlayer.location, 0)
        }
    }

    @MainActor
    func test_setVerseRuns_changesThePlayingRequestsVerseRuns() async throws {
        let suras = quran.suras
        try await player.play(
            reciter: gappedReciter, rate: 1, from: suras[0].firstVerse, to: suras[0].lastVerse,
            verseRuns: .finite(1), listRuns: .finite(2)
        )

        player.setVerseRuns(.indefinite)

        guard case .playing(let request) = queuePlayer.state else {
            return XCTFail("Expected playback to continue, got \(queuePlayer.state)")
        }
        XCTAssertEqual(request.frameRuns, .indefinite)
        XCTAssertEqual(request.requestRuns, .finite(2))
    }

    @MainActor
    func test_setRepeats_changesThePlayingRequestsRepeatsAndDelays() async throws {
        let suras = quran.suras
        try await player.play(
            reciter: gappedReciter, rate: 1, from: suras[0].firstVerse, to: suras[0].lastVerse,
            verseRuns: .finite(1), listRuns: .finite(1)
        )

        player.setRepeats(verseRuns: .finite(3), listRuns: .indefinite, verseDelay: .full, repetitionDelay: .oneSecond)

        guard case .playing(let request) = queuePlayer.state else {
            return XCTFail("Expected playback to continue, got \(queuePlayer.state)")
        }
        XCTAssertEqual(request.frameRuns, .finite(3))
        XCTAssertEqual(request.requestRuns, .indefinite)
        XCTAssertEqual(request.verseDelay, .full)
        XCTAssertEqual(request.repetitionDelay, .oneSecond)
    }

    @MainActor
    func testRespondsToQueuePlayerDelegate() async throws {
        let frameChanges = [(file: 0, frame: 2), (file: 2, frame: 0)]
        for i in 0 ..< 2 {
            // play
            try await runDownloadedTestCase(gapless: i == 0)

            // pause
            queuePlayer.actions?.playbackRateChanged(0)
            XCTAssertEqual(delegate.eventsDiffSinceLastCalled, [.onPlaybackPaused])

            // resume
            queuePlayer.actions?.playbackRateChanged(1)
            XCTAssertEqual(delegate.eventsDiffSinceLastCalled, [.onPlaybackResumed])

            // frame update
            let playerItem = AVPlayerItem(url: FileManager.documentsURL)
            let frameChange = frameChanges[i]
            queuePlayer.actions?.audioFrameChanged(frameChange.file, frameChange.frame, 1, playerItem, nil)
            XCTAssertEqual(delegate.eventsDiffSinceLastCalled, [.onPlaying(AyahNumber(quran: quran, sura: 1, ayah: 3)!, timesPlayed: 1)])

            // end playback
            queuePlayer.actions?.playbackEnded()
            XCTAssertEqual(delegate.eventsDiffSinceLastCalled, [.onPlaybackEnded])

            // cannot end playback again or change frame
            queuePlayer.actions?.playbackEnded()
            XCTAssertEqual(delegate.eventsDiffSinceLastCalled, [])
        }
    }

    @MainActor
    func test_playing_passesOnTheTimesTheAyahHasPlayed() async throws {
        try await runDownloadedTestCase(gapless: false)

        queuePlayer.actions?.audioFrameChanged(0, 0, 1, makePlayerItem(), nil)
        queuePlayer.actions?.audioFrameChanged(0, 0, 2, makePlayerItem(), nil)

        let ayah = AyahNumber(quran: quran, sura: 1, ayah: 1)!
        XCTAssertEqual(delegate.eventsDiffSinceLastCalled, [.onPlaying(ayah, timesPlayed: 1), .onPlaying(ayah, timesPlayed: 2)])
    }

    @MainActor
    func test_nowPlaying_publishesAKnownDurationWithTheFrameChange() async throws {
        try await runDownloadedTestCase(gapless: false)

        queuePlayer.actions?.audioFrameChanged(0, 0, 1, makePlayerItem(), 3)

        XCTAssertEqual(nowPlayingDuration, 3)
    }

    @MainActor
    func test_nowPlaying_publishesZeroUntilTheDurationLoads() async throws {
        try await runDownloadedTestCase(gapless: false)

        queuePlayer.actions?.audioFrameChanged(0, 0, 1, makePlayerItem(), nil)
        XCTAssertEqual(nowPlayingDuration, 0)

        queuePlayer.actions?.durationLoaded(4)
        XCTAssertEqual(nowPlayingDuration, 4)
    }

    @MainActor
    func test_play_thatIsNoLongerWanted_leavesThePlayerAlone() async throws {
        let played = try await player.play(
            reciter: gappedReciter, rate: 1, from: suras[0].firstVerse, to: suras[0].lastVerse,
            verseRuns: .finite(1), listRuns: .finite(1), stillWanted: { false }
        )

        XCTAssertFalse(played)
        guard case .stopped = queuePlayer.state else {
            return XCTFail("Expected nothing to play, got \(queuePlayer.state)")
        }
    }

    // MARK: Private

    private var player: QuranAudioPlayer!
    private var queuePlayer: QueuePlayerFake!
    private var delegate: QuranAudioPlayerDelegateClosures!

    private let quran = Quran.hafsMadani1405
    private let suras = Quran.hafsMadani1405.suras
    private let gappedReciter: Reciter = .gappedReciter
    private let gaplessReciter: Reciter = .gaplessReciter

    @MainActor
    private var nowPlayingDuration: TimeInterval? {
        MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyPlaybackDuration] as? TimeInterval
    }

    private func makePlayerItem() -> AVPlayerItem {
        AVPlayerItem(url: FileManager.documentsURL)
    }

    private func runDownloadedTestCase(gapless: Bool) async throws {
        if gapless {
            try await runDownloadedGaplessTestCase(
                from: suras[0].firstVerse,
                to: suras[0].lastVerse,
                files: ["001.mp3"],
                snaphot: false
            )
        } else {
            try await runDownloadedGappedTestCase(
                from: suras[0].firstVerse,
                to: suras[0].lastVerse,
                files: [
                    "001001.mp3",
                    "001002.mp3",
                    "001003.mp3",
                    "001004.mp3",
                    "001005.mp3",
                    "001006.mp3",
                    "001007.mp3",
                ],
                snaphot: false
            )
        }
    }

    @MainActor
    private func runDownloadedGappedTestCase(
        from: AyahNumber,
        to: AyahNumber,
        files: [String],
        snaphot: Bool = true,
        testName: String = #function
    ) async throws {
        let reciter = gappedReciter

        // test playing audio for downloaded gapped reciter
        try await player.play(reciter: reciter, rate: 1.0, from: from, to: to, verseRuns: .finite(1), listRuns: .finite(1))

        if snaphot {
            let state = queuePlayer.state
            assertSnapshot(matching: state, as: .json, testName: testName)
        }
    }

    @MainActor
    private func runDownloadedGaplessTestCase(
        from: AyahNumber,
        to: AyahNumber,
        files: [String],
        snaphot: Bool = true,
        testName: String = #function
    ) async throws {
        let reciter = gaplessReciter
        try reciter.prepareGaplessReciterForTests()

        // test playing audio for downloaded gapless reciter
        try await player.play(reciter: reciter, rate: 1.0, from: from, to: to, verseRuns: .finite(1), listRuns: .finite(1))

        if snaphot {
            let state = queuePlayer.state
            assertSnapshot(matching: state, as: .json, testName: testName)
        }
    }
}
