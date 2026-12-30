import QueuePlayer
import QuranAudio
import QuranKit
import ReciterService
import ReciterServiceFake
import XCTest
@testable import AudioBannerFeature
@testable import QuranAudioKit

@MainActor
final class AudioBannerTeacherPlaybackTests: XCTestCase {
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

    func test_play_withAnUnknownPath_returnsFalseAndPlaysNothing() async throws {
        let sut = await harness()

        let started = sut.viewModel.playForTeacher(reciterPath: "nobody", from: start, to: end, times: 1) { _ in }

        XCTAssertFalse(started)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertNil(sut.player.request)
    }

    func test_play_playsTheRangeTheTimesAskedWithEachAyahOnce() async throws {
        AudioPreferences.shared.verseRuns = .finite(3)
        AudioPreferences.shared.listRuns = .indefinite
        let sut = await harness()

        let started = sut.viewModel.playForTeacher(reciterPath: "husary", from: start, to: end, times: 4) { _ in }

        XCTAssertTrue(started)
        try await eventually { sut.player.request != nil }
        XCTAssertEqual(sut.player.request?.frameRuns, .finite(1))
        XCTAssertEqual(sut.player.request?.requestRuns, .finite(4))
        XCTAssertEqual(sut.player.request?.verseDelay, VerseDelay.none)
        XCTAssertEqual(sut.player.request?.repetitionDelay, RepetitionDelay.none)
        XCTAssertEqual(sut.player.request?.files.first?.url.absoluteString.contains("husary"), true)
    }

    func test_play_keepsThePickedReciterTheRecentsAndTheSavedRepeats() async throws {
        AudioPreferences.shared.verseRuns = .finite(3)
        let sut = await harness()
        let recentsBefore = UserDefaults.standard.object(forKey: "recentRecitersIdsKey") as? [Int]

        sut.viewModel.playForTeacher(reciterPath: "husary", from: start, to: end, times: 2) { _ in }
        try await eventually { sut.player.request != nil }

        XCTAssertEqual(ReciterPreferences.shared.lastSelectedReciterId, sut.reciter.id)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "recentRecitersIdsKey") as? [Int], recentsBefore)
        XCTAssertEqual(AudioPreferences.shared.verseRuns, .finite(3))
    }

    func test_play_beforeTheRecitersLoad_returnsTrueAndStartsOnceTheyHave() async throws {
        let start = start
        let end = end
        var started = false
        let sut = await harness { started = $0.playForTeacher(reciterPath: "husary", from: start, to: end, times: 1) { _ in } }

        XCTAssertTrue(started)
        try await eventually { sut.player.request != nil }
    }

    func test_events_tellTheHostEachAyahTheEndAndNothingAfter() async throws {
        let (sut, events) = try await playingForTeacher()

        sut.player.reach(file: 0, frame: 0, timesPlayed: 1)
        sut.player.reach(file: 1, frame: 0, timesPlayed: 1)
        sut.player.playToEnd()
        sut.player.reach(file: 0, frame: 0)

        XCTAssertEqual(events.received, [.playing(start, timesPlayed: 1), .playing(start.next!, timesPlayed: 1), .rangeEnded])
    }

    func test_pausingAndResuming_tellTheHost() async throws {
        let (sut, events) = try await playingForTeacher()

        sut.viewModel.pauseRecitation()
        sut.viewModel.resumeRecitation()

        XCTAssertEqual(events.received, [.paused, .resumed])
    }

    func test_stoppingFromTheAudioBar_tellsTheHostItStopped() async throws {
        let (sut, events) = try await playingForTeacher()

        sut.viewModel.stopFromBanner()

        XCTAssertEqual(events.received, [.stopped])
    }

    func test_theHostStopping_isQuiet() async throws {
        let (sut, events) = try await playingForTeacher()

        sut.viewModel.stopHostPlayback()

        XCTAssertEqual(events.received, [])
    }

    func test_theHostStopping_whileTheAudioDownloads_keepsThePlayFromStartingAndSaysNothing() async throws {
        AudioPreferences.shared.streamingEnabled = false
        let sut = await harness()
        let events = LessonEventsSpy()
        sut.viewModel.playForTeacher(reciterPath: "husary", from: start, to: end, times: 1, events: events.receive)
        try await eventually { events.received.contains(.downloading) }

        sut.viewModel.stopHostPlayback()
        await sut.downloader.cancelAllAudioDownloads()
        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertNil(sut.player.request)
        XCTAssertEqual(sut.player.plays, 0)
        XCTAssertEqual(events.received, [.downloading])
        XCTAssertEqual(sut.bannerState, .readyToPlay)
    }

    func test_offWiFi_tellsTheHostItIsAskingAndDecliningEndsThePlay() async throws {
        AudioPreferences.shared.streamingEnabled = false
        let sut = await harness()
        sut.network.onWiFi = false
        let events = LessonEventsSpy()

        sut.viewModel.playForTeacher(reciterPath: "husary", from: start, to: end, times: 1, events: events.receive)
        try await eventually { sut.bannerState == .confirmingDownload }
        sut.viewModel.declineDownloadFromBanner()

        XCTAssertEqual(events.received, [.askingToDownload, .downloadFailed])
    }

    func test_offWiFi_aDownloadTheReaderAgreedTo_isNotAskedAbout() async throws {
        AudioPreferences.shared.streamingEnabled = false
        let sut = await harness()
        sut.network.onWiFi = false
        let events = LessonEventsSpy()

        sut.viewModel.playForTeacher(reciterPath: "husary", from: start, to: end, times: 1, allowingDownload: true, events: events.receive)
        try await eventually { sut.bannerState == .downloading }

        XCTAssertEqual(events.received, [.downloading])
    }

    func test_teacherDownloadURL_isTheSurasFileWhenPlayingWouldDownloadIt() async throws {
        AudioPreferences.shared.streamingEnabled = false
        let teacher = Reciter.gaplessReciter
        let sut = await AudioBannerHarness(pages: [start.page], extraReciters: [teacher])
        let url = { sut.viewModel.teacherDownloadURL(reciterPath: teacher.directory, sura: self.start.sura) }
        addTeardownBlock { Reciter.cleanUpAudio() }

        XCTAssertEqual(url(), teacher.remoteURL(sura: start.sura))
        XCTAssertNil(sut.viewModel.teacherDownloadURL(reciterPath: "nobody", sura: start.sura))

        AudioPreferences.shared.streamingEnabled = true
        XCTAssertNil(url(), "Streamed")

        AudioPreferences.shared.streamingEnabled = false
        let file = teacher.localURL(sura: start.sura).url
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
        XCTAssertNotNil(url(), "An empty file is downloaded again")
        try Data("audio".utf8).write(to: file)
        XCTAssertNil(url())
    }

    func test_aLocalFileThatCannotPlay_isDeletedAndTheHostHearsItFailed() async throws {
        let (sut, events) = try await playingForTeacher()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp3")
        try Data("broken".utf8).write(to: file)

        sut.player.fail(playing: file)

        XCTAssertEqual(events.received, [.playFailed])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func test_theBannerShowsTheTeachersNameWhileItIsSet() async throws {
        let sut = await harness()

        sut.viewModel.displayedReciterName = "Al-Husary"

        guard case .readyToPlay(let shown) = sut.viewModel.audioBannerState else {
            return XCTFail("Not ready to play")
        }
        XCTAssertEqual(shown, "Al-Husary")
        sut.viewModel.displayedReciterName = nil
        guard case .readyToPlay(let picked) = sut.viewModel.audioBannerState else {
            return XCTFail("Not ready to play")
        }
        XCTAssertNotEqual(picked, "Al-Husary")
    }

    func test_theBannersPlay_isSwallowedWhenTheHostTakesIt() async throws {
        let sut = await harness()
        var asked = 0
        sut.viewModel.swallowsBannerPlay = { asked += 1; return true }

        sut.viewModel.playFromBanner()
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(asked, 1)
        XCTAssertNil(sut.player.request)
    }

    func test_aPlayTheReaderStarts_tellsTheHostButTheHostsOwnPlaysDoNot() async throws {
        let sut = await harness()
        var told = 0
        sut.viewModel.onReaderPlayback = { told += 1 }

        sut.viewModel.playForTeacher(reciterPath: "husary", from: start, to: end, times: 1) { _ in }
        try await eventually { sut.player.plays == 1 }
        sut.viewModel.playForHost(from: start, to: end, verseRuns: 1) { _ in }
        try await eventually { sut.player.plays == 2 }
        XCTAssertEqual(told, 0)

        sut.viewModel.play(from: start, to: start, repeatVerses: false)
        try await eventually { sut.player.plays == 3 }
        XCTAssertEqual(told, 1)
    }

    func test_memorise_stillHearsAFailedPlayAsStopped() async throws {
        let sut = await harness()
        var received: [AudioBannerHostEvent] = []
        sut.viewModel.playForHost(from: start, to: end, verseRuns: 1) { received.append($0) }
        try await eventually { sut.bannerState == .playing }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp3")
        try Data("broken".utf8).write(to: file)

        sut.player.fail(playing: file)

        XCTAssertEqual(received, [.stopped])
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

    private var midSuraPage: Page { quran.pages[2] }
    private var start: AyahNumber { midSuraPage.firstVerse }
    private var end: AyahNumber { start.next!.next! }

    private func harness(beforeStart: (AudioBannerViewModel) -> Void = { _ in }) async -> AudioBannerHarness {
        await AudioBannerHarness(pages: [midSuraPage], extraReciters: [Reciter.teacherReciter], beforeStart: beforeStart)
    }

    private func playingForTeacher() async throws -> (AudioBannerHarness, LessonEventsSpy) {
        let sut = await harness()
        let events = LessonEventsSpy()
        sut.viewModel.playForTeacher(reciterPath: "husary", from: start, to: end, times: 1, events: events.receive)
        try await eventually { sut.bannerState == .playing }
        return (sut, events)
    }
}

@MainActor
private final class LessonEventsSpy {
    private(set) var received: [AudioBannerLessonEvent] = []

    func receive(_ event: AudioBannerLessonEvent) {
        received.append(event)
    }
}
