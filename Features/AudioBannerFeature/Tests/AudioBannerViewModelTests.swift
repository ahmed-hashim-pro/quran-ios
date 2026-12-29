import AdvancedAudioOptionsFeature
import BatchDownloader
import Localization
import NetworkSupport
import QueuePlayer
import QuranAudio
import QuranKit
import QuranLocalization
import ReciterService
import ReciterServiceFake
import XCTest
@testable import AudioBannerFeature
@testable import QuranAudioKit
@testable import UIx

@MainActor
final class AudioBannerViewModelTests: XCTestCase {
    // MARK: Internal

    override func setUp() async throws {
        try await super.setUp()
        preferences = UserDefaultsSnapshot(keys: Self.preferenceKeys)
    }

    override func tearDown() async throws {
        preferences.restore()
        try await super.tearDown()
    }

    // MARK: - Repeat

    func test_repeatButton_cyclesThePlayingVersesRepeatsWithoutSavingThem() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.viewModel.playFromBanner()
        try await eventually { sut.player.request != nil }

        var cycle: [Runs?] = []
        for _ in 0 ..< 5 {
            sut.viewModel.cycleRepeatFromBanner()
            cycle.append(sut.player.request?.frameRuns)
        }

        XCTAssertEqual(cycle, [.finite(2), .finite(3), .finite(4), .indefinite, .finite(1)])
        sut.viewModel.cycleRepeatFromBanner()
        XCTAssertEqual(sut.viewModel.audioOptionsSummary.verseRuns, .finite(2))
        XCTAssertEqual(AudioPreferences.shared.verseRuns, .finite(1))
    }

    // MARK: - Now Playing

    func test_playingAnAyah_namesItsSurahAndNumber() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .playing }

        sut.player.reach(file: 1, frame: 0)

        let ayah = midSuraPage.firstVerse.next!
        XCTAssertEqual(
            sut.viewModel.nowPlaying?.accessibilityText,
            lFormat("audiobar_now_playing", table: .android, ayah.sura.localizedName(), NumberFormatter.shared.format(ayah.ayah))
        )
    }

    func test_stopping_clearsTheSurahAndAyah() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .playing }
        sut.player.reach(file: 0, frame: 0)
        XCTAssertNotNil(sut.viewModel.nowPlaying)

        sut.viewModel.stopFromBanner()

        XCTAssertNil(sut.viewModel.nowPlaying)
        XCTAssertEqual(sut.bannerState, .readyToPlay)
    }

    // MARK: - Where to Start

    func test_play_onAPageWithSeveralSurahStarts_asksWhereToStart() async {
        let sut = await AudioBannerHarness(pages: [quran.pages.last!])

        sut.viewModel.playFromBanner()

        XCTAssertEqual(sut.viewModel.modalRequest?.owner, "playback_start")
        XCTAssertEqual(sut.viewModel.modalRequest?.kind, "sheet")
        XCTAssertNil(sut.player.request)
    }

    func test_play_onAPageARememberedRangeCovers_asksWhereToStart() async {
        AudioPreferences.shared.saveLastPlaybackRange(LastPlaybackRange(
            start: midSuraPage.firstVerse, end: quran.pages[3].firstVerse, verseRuns: .finite(2), listRuns: .finite(1)
        ))
        let sut = await AudioBannerHarness(pages: [midSuraPage])

        sut.viewModel.playFromBanner()

        XCTAssertEqual(sut.viewModel.modalRequest?.owner, "playback_start")
    }

    func test_play_onAPageWithOnePlaceToStart_playsTheWholePage() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])

        sut.viewModel.playFromBanner()

        try await eventually { sut.player.request != nil }
        XCTAssertNil(sut.viewModel.modalRequest)
    }

    func test_choosingTheRememberedRange_playsItWithItsRepeats() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        let start = midSuraPage.firstVerse
        let range = LastPlaybackRange(start: start, end: start.next!.next!, verseRuns: .finite(3), listRuns: .indefinite)

        sut.viewModel.play(from: .lastRange(range))

        try await eventually { sut.player.request != nil }
        XCTAssertEqual(sut.player.request?.files.count, 3)
        XCTAssertEqual(sut.player.request?.frameRuns, .finite(3))
        XCTAssertEqual(sut.player.request?.requestRuns, .indefinite)
        XCTAssertEqual(AudioPreferences.shared.verseRuns, .finite(1), "Playing the remembered range leaves the saved repeats alone")
    }

    func test_playingFromTheAudioOptions_remembersTheRange() async {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        let start = midSuraPage.firstVerse
        let end = start.next!

        sut.viewModel.updateAudioOptions(to: AdvancedAudioOptions(
            reciter: sut.reciter, start: start, end: end,
            verseRuns: .finite(2), listRuns: .finite(3), verseDelay: .none, repetitionDelay: .oneSecond
        ))

        XCTAssertEqual(
            AudioPreferences.shared.lastPlaybackRange(in: quran),
            LastPlaybackRange(start: start, end: end, verseRuns: .finite(2), listRuns: .finite(3))
        )
    }

    func test_playingAPage_keepsTheRememberedRange() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let range = LastPlaybackRange(
            start: quran.suras[35].firstVerse, end: quran.suras[35].lastVerse, verseRuns: .finite(2), listRuns: .finite(1)
        )
        AudioPreferences.shared.saveLastPlaybackRange(range)
        let sut = await AudioBannerHarness(pages: [midSuraPage])

        sut.viewModel.playFromBanner()
        try await eventually { sut.player.request != nil }

        XCTAssertEqual(AudioPreferences.shared.lastPlaybackRange(in: quran), range)
    }

    // MARK: - Audio Options

    func test_applyingTheOptionsToThePlayingRange_changesItsRepeatsWithoutRestarting() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .playing }
        var options = try XCTUnwrap(sut.viewModel.audioOptionsToShow())

        options.verseRuns = .finite(3)
        options.listRuns = .indefinite
        options.verseDelay = .half
        sut.viewModel.updateAudioOptions(to: options)

        XCTAssertEqual(sut.player.plays, 1)
        XCTAssertEqual(sut.player.request?.frameRuns, .finite(3))
        XCTAssertEqual(sut.player.request?.requestRuns, .indefinite)
        XCTAssertEqual(sut.player.request?.verseDelay, .half)
        XCTAssertEqual(sut.viewModel.audioOptionsSummary.verseRuns, .finite(3))
        XCTAssertEqual(sut.bannerState, .playing)
    }

    func test_applyingTheOptionsToAnotherRange_playsItFromItsStart() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .playing }
        var options = try XCTUnwrap(sut.viewModel.audioOptionsToShow())

        options.end = options.start.next!
        sut.viewModel.updateAudioOptions(to: options)

        try await eventually { sut.player.plays == 2 }
        XCTAssertEqual(sut.player.request?.files.count, 2)
    }

    func test_optionsWhileStopped_showTheRememberedRangeCoveringThePage() async throws {
        let start = midSuraPage.firstVerse
        let range = LastPlaybackRange(start: start, end: quran.pages[3].firstVerse, verseRuns: .finite(2), listRuns: .finite(3))
        AudioPreferences.shared.saveLastPlaybackRange(range)
        let sut = await AudioBannerHarness(pages: [midSuraPage])

        let options = try XCTUnwrap(sut.viewModel.audioOptionsToShow())

        XCTAssertEqual(options.start, range.start)
        XCTAssertEqual(options.end, range.end)
        XCTAssertEqual(options.verseRuns, .finite(2))
        XCTAssertEqual(options.listRuns, .finite(3))
    }

    func test_optionsWhileStopped_showThePageWhenNoRememberedRangeCoversIt() async throws {
        AudioPreferences.shared.saveLastPlaybackRange(LastPlaybackRange(
            start: quran.suras[35].firstVerse, end: quran.suras[35].lastVerse, verseRuns: .finite(2), listRuns: .finite(1)
        ))
        let sut = await AudioBannerHarness(pages: [midSuraPage])

        let options = try XCTUnwrap(sut.viewModel.audioOptionsToShow())

        XCTAssertEqual(options.start, midSuraPage.firstVerse)
        XCTAssertEqual(options.verseRuns, AudioPreferences.shared.verseRuns)
    }

    // MARK: - Reciter

    func test_choosingAReciterWhilePlaying_keepsTheRecitationGoingForTheNextPlay() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .playing }
        let request = sut.player.request

        sut.viewModel.onSelectedReciterChanged(to: .gaplessReciter)

        XCTAssertEqual(sut.bannerState, .playing)
        XCTAssertEqual(sut.player.request, request)
        XCTAssertEqual(sut.player.plays, 1)
        XCTAssertEqual(ReciterPreferences.shared.lastSelectedReciterId, Reciter.gaplessReciter.id)
    }

    // MARK: - Downloading off Wi-Fi

    func test_play_offWiFi_asksBeforeDownloading() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.network.onWiFi = false

        sut.viewModel.playFromBanner()

        try await eventually { sut.bannerState == .confirmingDownload }
        let downloads = await sut.downloader.runningAudioDownloads()
        XCTAssertTrue(downloads.isEmpty)
        XCTAssertNil(sut.player.request)
    }

    func test_acceptingTheDownloadOffWiFi_downloadsWithoutAskingAgain() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.network.onWiFi = false
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .confirmingDownload }

        sut.viewModel.acceptDownloadFromBanner()

        try await eventually { sut.bannerState == .downloading }
        var downloads = await sut.downloader.runningAudioDownloads()
        for _ in 0 ..< 100 where downloads.isEmpty {
            try await Task.sleep(nanoseconds: 10_000_000)
            downloads = await sut.downloader.runningAudioDownloads()
        }
        XCTAssertEqual(downloads.count, 1)
        XCTAssertEqual(sut.bannerState, .downloading)
    }

    func test_decliningTheDownloadOffWiFi_stops() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.network.onWiFi = false
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .confirmingDownload }

        sut.viewModel.declineDownloadFromBanner()

        XCTAssertEqual(sut.bannerState, .readyToPlay)
        let downloads = await sut.downloader.runningAudioDownloads()
        XCTAssertTrue(downloads.isEmpty)
    }

    func test_play_onWiFi_downloadsWithoutAsking() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])

        sut.viewModel.playFromBanner()

        try await eventually { sut.bannerState == .downloading }
    }

    func test_streamingOffWiFi_playsWithoutAsking() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.network.onWiFi = false

        sut.viewModel.playFromBanner()

        try await eventually { sut.player.request != nil }
        XCTAssertEqual(sut.bannerState, .playing)
    }

    // MARK: - Playing on Open

    func test_playOnOpen_streamsTheOpenPageWithStreamingOff() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage]) { $0.playOnOpen() }
        sut.network.onWiFi = false

        try await eventually { sut.player.request != nil }

        XCTAssertEqual(sut.bannerState, .playing)
        XCTAssertEqual(sut.player.request?.files.first?.url.isFileURL, false)
        XCTAssertFalse(AudioPreferences.shared.streamingEnabled)
    }

    func test_playOnOpen_playsOnlyOnce() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage]) { $0.playOnOpen() }
        try await eventually { sut.player.request != nil }
        sut.viewModel.stopFromBanner()
        XCTAssertEqual(sut.bannerState, .readyToPlay)

        sut.viewModel.playFromBanner()

        try await eventually { sut.bannerState == .downloading }
    }

    func test_playOnOpen_onAPageWithSeveralSurahStarts_asksWhereToStartWithoutStreaming() async throws {
        let page = quran.pages.last!
        let sut = await AudioBannerHarness(pages: [page]) { $0.playOnOpen() }
        try await eventually { sut.viewModel.modalRequest?.owner == "playback_start" }

        sut.viewModel.play(from: .sura(page.startSura))

        try await eventually { sut.bannerState == .downloading }
        XCTAssertNil(sut.player.request)
    }

    // MARK: - A newer play

    func test_acceptingTheDownloadOffWiFi_neverShowsPlayOnTheWay() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.network.onWiFi = false
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .confirmingDownload }

        sut.viewModel.acceptDownloadFromBanner()

        XCTAssertNotEqual(sut.bannerState, .readyToPlay)
    }

    func test_anAcceptedDownloadReplacedAtOnce_tellsTheNewerPlayNothing() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.network.onWiFi = false
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .confirmingDownload }
        let ayah = quran.suras[1].verses[1]
        let onPhone = [quran.firstVerse, ayah].map { sut.reciter.localURL(ayah: $0).url }
        sut.fileSystem.files.formUnion(onPhone)
        var events: [AudioBannerLessonEvent] = []

        sut.viewModel.acceptDownloadFromBanner()
        // Lets the accepted play reach its first wait.
        await Task.yield()
        sut.viewModel.playForTeacher(reciterPath: sut.reciter.directory, from: ayah, to: ayah, times: 1) { events.append($0) }
        try await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertFalse(events.contains(.downloading), "\(events)")
    }

    func test_aHostStoppedDownloadThatFails_saysNothing() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        let ayah = quran.suras[1].verses[1]
        sut.viewModel.playForHost(from: ayah, to: ayah, verseRuns: 1) { _ in }
        try await eventually { sut.session.downloads.count > 0 }

        sut.viewModel.stopHostPlayback()
        try await sut.failDownload()
        try await eventually { sut.bannerState == .readyToPlay }
        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertNil(sut.viewModel.error)
    }

    func test_playingSomethingElseWhileAudioDownloads_neverPlaysTheReplacedRange() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.viewModel.playFromBanner()
        try await eventually { sut.session.downloads.count > 0 }
        AudioPreferences.shared.streamingEnabled = true
        let ayah = quran.suras[1].verses[1]

        sut.viewModel.play(from: ayah, to: ayah, repeatVerses: false)

        try await eventually { sut.player.request != nil }
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(sut.player.plays, 1)
        XCTAssertEqual(sut.player.request?.files.count, 1)
        XCTAssertEqual(sut.bannerState, .playing)
    }

    func test_aReplacedDownloadThatFails_leavesTheNewerPlayAlone() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.viewModel.playFromBanner()
        try await eventually { sut.session.downloads.count > 0 }
        sut.network.onWiFi = false
        sut.viewModel.playFromBanner()
        try await eventually { sut.bannerState == .confirmingDownload }

        try await sut.failDownload()
        try await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertEqual(sut.bannerState, .confirmingDownload)
        XCTAssertNil(sut.viewModel.error)
    }

    func test_playingWhileAnEarlierDownloadIsWatched_keepsPauseAndStop() async throws {
        AudioPreferences.shared.streamingEnabled = true
        let earlier = Reciter.gappedReciter.localURL(ayah: quran.suras[2].firstVerse)
        let sut = await AudioBannerHarness(
            pages: [midSuraPage],
            runningDownload: [DownloadRequest(url: URL(validURL: "https://example.com/earlier.mp3"), destination: earlier)]
        )
        try await eventually { sut.bannerState == .downloading }
        let ayah = quran.suras[1].verses[1]

        sut.viewModel.play(from: ayah, to: ayah, repeatVerses: false)

        try await eventually { sut.player.request != nil }
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(sut.bannerState, .playing)
        let running = await sut.downloader.runningAudioDownloads()
        XCTAssertEqual(running.count, 1, "The earlier download goes on")
    }

    func test_aHostPlayStoppedAtOnceWhileAnEarlierPlayDownloads_leavesTheBarReady() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        sut.viewModel.playFromBanner()
        try await eventually { sut.session.downloads.count > 0 }
        AudioPreferences.shared.streamingEnabled = true
        let ayah = quran.suras[1].verses[1]

        sut.viewModel.playForHost(from: ayah, to: ayah, verseRuns: 1) { _ in }
        sut.viewModel.stopHostPlayback()
        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertNil(sut.player.request)
        XCTAssertEqual(sut.bannerState, .readyToPlay)
    }

    // MARK: - A stream that cannot load

    func test_aStreamThatCannotLoad_saysThereIsNoConnection() async throws {
        let sut = try await streaming { $0.playFromBanner() }

        sut.player.fail(playing: remoteFile)

        XCTAssertEqual(sut.viewModel.error?.localizedDescription, NetworkError.notConnectedToInternet.localizedDescription)
        XCTAssertEqual(sut.bannerState, .readyToPlay)
    }

    func test_aHostStreamThatCannotLoad_tellsTheHostAndSaysSoOnce() async throws {
        var events: [AudioBannerHostEvent] = []
        let ayah = quran.suras[1].verses[1]
        let sut = try await streaming { $0.playForHost(from: ayah, to: ayah, verseRuns: 1) { events.append($0) } }

        sut.player.fail(playing: remoteFile)

        XCTAssertEqual(events, [.stopped])
        XCTAssertNotNil(sut.viewModel.error)
    }

    func test_aTeacherStreamThatCannotLoad_isLeftToTheLesson() async throws {
        var events: [AudioBannerLessonEvent] = []
        let ayah = quran.suras[1].verses[1]
        let reciter = Reciter.gappedReciter
        let sut = try await streaming {
            $0.playForTeacher(reciterPath: reciter.directory, from: ayah, to: ayah, times: 1) { events.append($0) }
        }

        sut.player.fail(playing: remoteFile)

        XCTAssertEqual(events, [.playFailed])
        XCTAssertNil(sut.viewModel.error)
    }

    // MARK: - The timing database of a streamed gapless reciter

    func test_cancellingTheDatabaseDownload_playsNothingAndShowsNoError() async throws {
        let sut = try await downloadingDatabase()

        await sut.viewModel.cancelDownload()
        try await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertEqual(sut.player.plays, 0)
        XCTAssertNil(sut.viewModel.error)
        XCTAssertEqual(sut.bannerState, .readyToPlay)
    }

    func test_aFailedDatabaseDownload_showsItsReason() async throws {
        let sut = try await downloadingDatabase()

        try await sut.failDownload()
        try await eventually { sut.viewModel.error != nil }

        XCTAssertTrue(sut.viewModel.error is NetworkError, "\(String(describing: sut.viewModel.error))")
        XCTAssertEqual(sut.player.plays, 0)
        XCTAssertEqual(sut.bannerState, .readyToPlay)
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

    private var remoteFile: URL { URL(validURL: "https://example.com/002002.mp3") }

    private func streaming(_ play: (AudioBannerViewModel) -> Void) async throws -> AudioBannerHarness {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        play(sut.viewModel)
        try await eventually { sut.player.request != nil }
        return sut
    }

    private func downloadingDatabase() async throws -> AudioBannerHarness {
        AudioPreferences.shared.streamingEnabled = true
        let sut = await AudioBannerHarness(pages: [midSuraPage], extraReciters: [.gaplessReciter])
        ReciterPreferences.shared.lastSelectedReciterId = Reciter.gaplessReciter.id
        sut.viewModel.playFromBanner()
        try await eventually { sut.session.downloads.count > 0 }
        return sut
    }
}
