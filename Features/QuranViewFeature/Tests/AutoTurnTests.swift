import UIKit
import XCTest
@testable import QuranViewFeature

@MainActor
final class AutoTurnTests: XCTestCase {
    // MARK: Internal

    override func setUp() async throws {
        try await super.setUp()
        clearSettings()
    }

    override func tearDown() async throws {
        clearSettings()
        try await super.tearDown()
    }

    // MARK: Timing

    func test_smartGivesAPageItsShareOfAFullPage() {
        XCTAssertEqual(AutoTurnSettings.smartSeconds(fullPageSeconds: 100, words: 50, fullPageWords: 100), 50)
        XCTAssertEqual(AutoTurnSettings.smartSeconds(fullPageSeconds: 100, words: 150, fullPageWords: 100), 150)
    }

    func test_smartNeverGoesUnderFifteenSeconds() {
        XCTAssertEqual(AutoTurnSettings.smartSeconds(fullPageSeconds: 100, words: 1, fullPageWords: 100), 15)
    }

    func test_smartUsesTheFullPageTimeWhenTheWordsAreUnknown() {
        XCTAssertEqual(AutoTurnSettings.smartSeconds(fullPageSeconds: 105, words: 0, fullPageWords: 100), 105)
        XCTAssertEqual(AutoTurnSettings.smartSeconds(fullPageSeconds: 105, words: 40, fullPageWords: 0), 105)
    }

    func test_aFullPageIsTheMedianOfTheNonEmptyPages() {
        XCTAssertEqual(AutoTurnSettings.fullPageWords([0, 10, 30, 20, 0]), 20)
        XCTAssertEqual(AutoTurnSettings.fullPageWords([0, 0]), 0)
    }

    func test_nudgeMovesTheActiveTimeInFiveSecondStepsWithinItsRange() {
        let settings = AutoTurnSettings()
        settings.save(smart: false, fixedSeconds: 12, fullPageSeconds: 105)

        XCTAssertEqual(settings.nudge(-1), 10)
        XCTAssertEqual(settings.nudge(1), 15)
        XCTAssertEqual(settings.fullPageSeconds, 105)
        XCTAssertTrue(settings.isSetUp)
    }

    func test_aFreshInstallIsSmartAtAndroidsDefaults() {
        let settings = AutoTurnSettings()

        XCTAssertTrue(settings.smart)
        XCTAssertEqual(settings.fullPageSeconds, 105)
        XCTAssertEqual(settings.fixedSeconds, 90)
        XCTAssertFalse(settings.isSetUp)
    }

    // MARK: Running

    func test_startingOnceSetUpRunsAtOnceAndHidesTheBars() {
        let reader = FakeReader()
        let sut = makeSetUpController(reader)

        sut.onStartRequested()

        XCTAssertEqual(sut.state, .running)
        XCTAssertEqual(reader.chromeVisible, [false])
        XCTAssertEqual(sut.duration, 90)
        sut.stopQuietly()
    }

    func test_aTapOnThePagePausesAndCarriesOn() {
        let reader = FakeReader()
        let sut = makeSetUpController(reader)
        sut.onStartRequested()

        XCTAssertTrue(sut.onPageTapped())
        XCTAssertEqual(sut.state, .paused)
        XCTAssertTrue(sut.onPageTapped())
        XCTAssertEqual(sut.state, .running)
        sut.stopQuietly()
    }

    func test_aTapWhileStoppedIsLeftToTheReader() {
        let sut = makeSetUpController(FakeReader())

        XCTAssertFalse(sut.onPageTapped())
    }

    func test_thePageTurnsWhenItsTimeIsUp() {
        let reader = FakeReader()
        let sut = makeSetUpController(reader)
        sut.onStartRequested()

        sut.advance(by: 89)
        XCTAssertEqual(reader.turns, 0)
        sut.advance(by: 1)

        XCTAssertEqual(reader.turns, 1)
        XCTAssertEqual(sut.state, .running)
        sut.stopQuietly()
    }

    func test_aPageShownByHandStartsItsTimeAgain() {
        let reader = FakeReader()
        let sut = makeSetUpController(reader)
        sut.onStartRequested()
        sut.advance(by: 60)

        sut.onPageShown()

        XCTAssertEqual(sut.elapsed, 0)
        sut.stopQuietly()
    }

    func test_theLastPageStopsItWithAndroidsMessage() {
        let reader = FakeReader()
        reader.atLastPage = true
        let sut = makeSetUpController(reader)
        sut.onStartRequested()

        sut.advance(by: 90)

        XCTAssertEqual(sut.state, .idle)
        XCTAssertEqual(reader.chromeVisible, [false, true])
        XCTAssertEqual(reader.messages.count, 1)
    }

    func test_aRecitationStartingStopsIt() {
        let reader = FakeReader()
        let sut = makeSetUpController(reader)
        sut.onStartRequested()

        sut.onRecitationStarted()

        XCTAssertEqual(sut.state, .idle)
        XCTAssertEqual(reader.messages.count, 1)
    }

    func test_itWillNotStartWhileARecitationPlays() {
        let reader = FakeReader()
        reader.reciting = true
        let sut = makeSetUpController(reader)

        sut.onStartRequested()

        XCTAssertEqual(sut.state, .idle)
        XCTAssertEqual(reader.messages.count, 1)
    }

    func test_backStopsItAndStaysOnThePageReached() {
        let reader = FakeReader()
        let sut = makeSetUpController(reader)
        sut.onStartRequested()

        XCTAssertTrue(sut.onBackRequested())

        XCTAssertEqual(sut.state, .idle)
        XCTAssertEqual(reader.turns, 0)
        XCTAssertFalse(sut.onBackRequested())
    }

    func test_twoPagesShowingGetEachTheirTime() {
        let reader = FakeReader()
        reader.pages = [10, 11]
        let sut = makeSetUpController(reader)

        sut.onStartRequested()

        XCTAssertEqual(sut.duration, 180)
        sut.stopQuietly()
    }

    func test_aLongPressOnAnAyahPauses() {
        let sut = makeSetUpController(FakeReader())
        sut.onStartRequested()

        sut.pauseIfRunning()

        XCTAssertEqual(sut.state, .paused)
        sut.stopQuietly()
    }

    // MARK: Private

    private let keys = ["smart", "fixed_seconds", "full_page_seconds", "set_up"].map { "auto_page_turn.\($0)" }

    private func clearSettings() {
        for key in keys {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func makeSetUpController(_ reader: FakeReader) -> AutoTurnController {
        let settings = AutoTurnSettings()
        settings.save(smart: false, fixedSeconds: 90, fullPageSeconds: 105)
        return AutoTurnController(host: reader.host, settings: settings)
    }
}

@MainActor
private final class FakeReader {
    var pages = [3]
    var atLastPage = false
    var reciting = false
    private(set) var turns = 0
    private(set) var chromeVisible: [Bool] = []
    private(set) var messages: [String] = []

    var host: AutoTurnHost {
        AutoTurnHost(
            visiblePages: { [unowned self] in pages },
            turnToNextPage: { [unowned self] in
                guard !atLastPage else { return false }
                turns += 1
                return true
            },
            setChromeVisible: { [unowned self] in chromeVisible.append($0) },
            isRecitationPlaying: { [unowned self] in reciting },
            loadWordsPerPage: { nil },
            scrollPage: { _ in },
            showMessage: { [unowned self] in messages.append($0) },
            presentSheet: { _ in }
        )
    }
}
