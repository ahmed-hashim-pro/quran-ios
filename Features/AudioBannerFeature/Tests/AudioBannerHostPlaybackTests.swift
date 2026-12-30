import QueuePlayer
import QuranAudio
import QuranKit
import XCTest
@testable import AudioBannerFeature
@testable import QuranAudioKit

@MainActor
final class AudioBannerHostPlaybackTests: XCTestCase {
    // MARK: Internal

    override func setUp() async throws {
        try await super.setUp()
        preferences = UserDefaultsSnapshot(keys: Self.preferenceKeys)
        AudioPreferences.shared.streamingEnabled = true
    }

    override func tearDown() async throws {
        preferences.restore()
        try await super.tearDown()
    }

    func test_play_playsTheRangeOnceWithEachAyahRepeatedAndTheSavedDelays() async throws {
        AudioPreferences.shared.verseRuns = .finite(2)
        AudioPreferences.shared.listRuns = .indefinite
        AudioPreferences.shared.verseDelay = .full
        AudioPreferences.shared.repetitionDelay = .oneSecond
        let sut = await AudioBannerHarness(pages: [midSuraPage])

        sut.viewModel.playForHost(from: start, to: end, verseRuns: 5) { _ in }

        try await eventually { sut.player.request != nil }
        XCTAssertEqual(sut.player.request?.files.count, 3)
        XCTAssertEqual(sut.player.request?.frameRuns, .finite(5))
        XCTAssertEqual(sut.player.request?.requestRuns, .finite(1))
        XCTAssertEqual(sut.player.request?.verseDelay, .full)
        XCTAssertEqual(sut.player.request?.repetitionDelay, .oneSecond)
        XCTAssertEqual(AudioPreferences.shared.verseRuns, .finite(2), "The host's repeats are not saved")
    }

    func test_play_beforeTheRecitersLoad_startsOnceTheyHave() async throws {
        let start = start
        let end = end
        let sut = await AudioBannerHarness(pages: [midSuraPage]) {
            $0.playForHost(from: start, to: end, verseRuns: 3) { _ in }
        }

        try await eventually { sut.player.request != nil }
        XCTAssertEqual(sut.player.request?.frameRuns, .finite(3))
    }

    func test_playing_tellsTheHostEachAyahWithTheTimesItPlayed() async throws {
        let (sut, events) = try await playingForHost()

        sut.player.reach(file: 0, frame: 0, timesPlayed: 1)
        sut.player.reach(file: 0, frame: 0, timesPlayed: 2)
        sut.player.reach(file: 1, frame: 0, timesPlayed: 1)

        XCTAssertEqual(events.received, [
            .playing(start, timesPlayed: 1), .playing(start, timesPlayed: 2), .playing(start.next!, timesPlayed: 1),
        ])
    }

    func test_playingToTheEnd_tellsTheHostTheRangeEnded() async throws {
        let (sut, events) = try await playingForHost()

        sut.player.playToEnd()

        XCTAssertEqual(events.received, [.rangeEnded])
        XCTAssertEqual(sut.bannerState, .readyToPlay)
    }

    func test_stoppingFromTheAudioBar_tellsTheHostItStopped() async throws {
        let (sut, events) = try await playingForHost()

        sut.viewModel.stopFromBanner()

        XCTAssertEqual(events.received, [.stopped])
    }

    func test_anotherPlay_tellsTheHostItStoppedAndNothingAfter() async throws {
        let (sut, events) = try await playingForHost()

        sut.viewModel.play(from: start, to: start, repeatVerses: false)
        try await eventually { sut.player.plays == 2 }
        sut.player.reach(file: 0, frame: 0)
        sut.player.playToEnd()

        XCTAssertEqual(events.received, [.stopped])
    }

    func test_pausingAndResuming_tellTheHost() async throws {
        let (sut, events) = try await playingForHost()

        sut.viewModel.pauseRecitation()
        sut.viewModel.resumeRecitation()
        sut.viewModel.pauseFromBanner()

        XCTAssertEqual(events.received, [.paused, .resumed, .paused])
        XCTAssertEqual(sut.bannerState, .paused)
    }

    func test_somethingElsePlayingInTheApp_stopsARecitationPlayingOrPaused() async throws {
        let (sut, events) = try await playingForHost()
        sut.viewModel.pauseRecitation()

        NotificationCenter.default.post(name: .quranRecitationShouldStop, object: nil)

        try await eventually { sut.player.request == nil }
        XCTAssertEqual(sut.bannerState, .readyToPlay)
        XCTAssertEqual(events.received, [.paused, .stopped])
    }

    func test_theHostStopping_stopsTheAudioAndTellsItNothing() async throws {
        let (sut, events) = try await playingForHost()

        sut.viewModel.stopHostPlayback()

        XCTAssertEqual(events.received, [])
        XCTAssertNil(sut.player.request)
        XCTAssertEqual(sut.bannerState, .readyToPlay)
    }

    func test_theHostPlayingAgain_endsItsPlayBeforeQuietly() async throws {
        let (sut, events) = try await playingForHost()

        sut.viewModel.playForHost(from: start.next!, to: end, verseRuns: 1, events: events.receive)
        try await eventually { sut.player.plays == 2 }
        sut.player.reach(file: 0, frame: 0)

        XCTAssertEqual(events.received, [.playing(start.next!, timesPlayed: 1)])
    }

    func test_theHostStopping_whileAskingToDownloadOffWiFi_stopsAsking() async throws {
        AudioPreferences.shared.streamingEnabled = false
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.network.onWiFi = false
        let events = HostEventsSpy()
        sut.viewModel.playForHost(from: start, to: end, verseRuns: 1, events: events.receive)
        try await eventually { sut.bannerState == .confirmingDownload }

        sut.viewModel.stopHostPlayback()

        XCTAssertEqual(sut.bannerState, .readyToPlay)
        XCTAssertEqual(events.received, [])
    }

    func test_decliningTheDownloadOffWiFi_tellsTheHostItStopped() async throws {
        AudioPreferences.shared.streamingEnabled = false
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.network.onWiFi = false
        let events = HostEventsSpy()
        sut.viewModel.playForHost(from: start, to: end, verseRuns: 1, events: events.receive)
        try await eventually { sut.bannerState == .confirmingDownload }

        sut.viewModel.declineDownloadFromBanner()

        XCTAssertEqual(events.received, [.stopped])
    }

    // MARK: Private

    private static let preferenceKeys = [
        "audioStreamingEnabled", "audioVerseRuns", "audioListRuns", "audioPlaybackRate",
        "LastSelectedQariId", "recentRecitersIdsKey", "audioVerseDelay", "audioRepetitionDelay",
        "lastPlayStartSura", "lastPlayStartAyah", "lastPlayEndSura", "lastPlayEndAyah",
        "lastPlayVerseRepeat", "lastPlayRangeRepeat",
    ]

    private var preferences: UserDefaultsSnapshot!
    private let quran = Quran.hafsMadani1405

    /// Starts and ends inside Al-Baqarah.
    private var midSuraPage: Page { quran.pages[2] }
    private var start: AyahNumber { midSuraPage.firstVerse }
    private var end: AyahNumber { start.next!.next! }

    private func playingForHost() async throws -> (AudioBannerHarness, HostEventsSpy) {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        let events = HostEventsSpy()
        sut.viewModel.playForHost(from: start, to: end, verseRuns: 2, events: events.receive)
        try await eventually { sut.bannerState == .playing }
        return (sut, events)
    }
}

@MainActor
private final class HostEventsSpy {
    private(set) var received: [AudioBannerHostEvent] = []

    func receive(_ event: AudioBannerHostEvent) {
        received.append(event)
    }
}
