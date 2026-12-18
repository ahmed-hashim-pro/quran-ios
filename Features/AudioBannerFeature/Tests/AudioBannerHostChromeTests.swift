import Combine
import QuranKit
import XCTest
@testable import AudioBannerFeature
@testable import QuranAudioKit
@testable import UIx

@MainActor
final class AudioBannerHostChromeTests: XCTestCase {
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

    func test_playFromHostDuringALesson_isSwallowedAndNothingPlays() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        var asked = 0
        sut.viewModel.swallowsBannerPlay = { asked += 1; return true }

        sut.viewModel.playFromHost()
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(asked, 1)
        XCTAssertNil(sut.player.request)
        XCTAssertNil(sut.viewModel.modalRequest)
    }

    func test_playFromHostOnAPageWithTwoPlacesToStart_asksWhereAndPlaysNothing() async throws {
        let sut = await AudioBannerHarness(pages: [quran.pages.last!])

        sut.viewModel.playFromHost()
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(sut.viewModel.modalRequest?.owner, "playback_start")
        XCTAssertNil(sut.player.request)
        XCTAssertEqual(sut.bannerState, .readyToPlay)
    }

    func test_hostAudioPublisherReportsStoppedPlayingPausedDownloadingAndConfirmingDownload() async throws {
        let sut = await AudioBannerHarness(pages: [midSuraPage])
        var seen: [AudioBannerHostAudio] = []
        let cancellable = sut.viewModel.hostAudioPublisher.sink { seen.append($0) }

        sut.viewModel.playFromHost()
        try await eventually { sut.bannerState == .playing }
        sut.viewModel.pauseRecitation()
        try await eventually { sut.bannerState == .paused }
        sut.viewModel.stopRecitation()
        try await eventually { sut.bannerState == .readyToPlay }

        AudioPreferences.shared.streamingEnabled = false
        sut.network.onWiFi = false
        sut.viewModel.playFromHost()
        try await eventually { sut.bannerState == .confirmingDownload }
        sut.viewModel.acceptDownloadFromBanner()
        try await eventually { sut.bannerState == .downloading }

        XCTAssertEqual(seen.prefix(5), [.stopped, .playing, .paused, .stopped, .confirmingDownload])
        XCTAssertTrue(seen.contains(.downloading))
        cancellable.cancel()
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
}
