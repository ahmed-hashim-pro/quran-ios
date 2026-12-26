import Combine
import NoorUI
import QuranKit
import UIKit
import XCTest
@testable import QuranViewFeature

@MainActor
final class QuranHostLinkTests: XCTestCase {
    // MARK: Internal

    override func setUp() async throws {
        try await super.setUp()
        themeStyle = ThemeService.shared.themeStyle
        appearance = ThemeService.shared.appearanceMode
    }

    override func tearDown() async throws {
        ThemeService.shared.themeStyle = themeStyle
        ThemeService.shared.appearanceMode = appearance
        try await super.tearDown()
    }

    func test_theFirstStateNamesPagePagesSuraJuzAndPrint() {
        let fake = FakeReader()
        fake.base.page = 100
        fake.base.pages = [100]
        fake.base.sura = 3
        fake.base.juz = 4
        fake.base.printName = "Madinah"
        let sut = fake.makeLink()

        XCTAssertEqual(sut.state?.page, 100)
        XCTAssertEqual(sut.state?.pages, [100])
        XCTAssertEqual(sut.state?.sura, 3)
        XCTAssertEqual(sut.state?.juz, 4)
        XCTAssertEqual(sut.state?.printName, "Madinah")
        XCTAssertEqual(sut.state?.busy, QuranHostBusy.none)
    }

    func test_twoChangesWithEqualStateReportOnce() async {
        let fake = FakeReader()
        let sut = fake.makeLink()
        var reported: [QuranHostState] = []
        sut.onState = { reported.append($0) }

        sut.changed()
        sut.changed()
        await settle()
        sut.changed()
        await settle()

        XCTAssertEqual(reported.count, 1)
    }

    func test_aPageChangeReportsOnce() async {
        let fake = FakeReader()
        let sut = fake.makeLink()
        var reported: [QuranHostState] = []
        sut.onState = { reported.append($0) }
        sut.changed()
        await settle()

        fake.base.page = 6
        fake.base.pages = [6]
        sut.changed()
        sut.changed()
        await settle()

        XCTAssertEqual(reported.map(\.page), [1, 6])
    }

    func test_whileAutoTurnOrVoiceFollowRunsOrTheReaderIsCovered_onlyBackRuns() {
        for busy in [QuranHostBusy.autoTurn, .voiceFollow, .covered] {
            let fake = FakeReader()
            fake.autoTurn = busy == .autoTurn
            fake.voiceFollow = busy == .voiceFollow
            fake.covered = busy == .covered
            let sut = fake.makeLink()
            XCTAssertEqual(sut.state?.busy, busy)

            let others: [QuranHostCommand] = [
                .goToPage(5), .turn(1), .showBars, .play, .pause, .resume, .stop, .toggleBookmark, .setTheme(.night),
                .setTranslation(true), .toggleVoiceFollow, .menu(.goTo, anchor: nil),
            ]
            others.forEach(sut.send)
            XCTAssertEqual(fake.calls, [], "\(busy)")

            sut.send(.back)
            XCTAssertEqual(fake.calls, ["back"], "\(busy)")
        }
    }

    func test_turnStopsAtPageOneAndTheLastPage() {
        let fake = FakeReader()
        let sut = fake.makeLink()

        fake.base.pages = [1]
        sut.send(.turn(-1))
        fake.base.pages = [604]
        sut.send(.turn(1))
        XCTAssertEqual(fake.calls, [])

        fake.base.pages = [10]
        sut.send(.turn(1))
        fake.base.pages = [10, 11]
        sut.send(.turn(1))
        sut.send(.turn(-1))
        XCTAssertEqual(fake.calls, ["goToPage 11", "goToPage 12", "goToPage 9"])
    }

    func test_afterAJumpTheStateNamesThePageAskedForAndTheWholeSpread() {
        var state = QuranHostState()

        state.place(visible: [page(4)], shown: [page(4), page(3)])

        XCTAssertEqual(state.page, 4)
        XCTAssertEqual(state.pages, [3, 4])
        XCTAssertEqual(state.sura, page(4).startSura.suraNumber)
        XCTAssertEqual(state.suras, [2])

        state.place(visible: [page(2)], shown: [page(1), page(2)])

        XCTAssertEqual(state.suras, [1, 2])
    }

    func test_theFirstTurnAfterAJumpLeavesTheSpread() {
        let fake = FakeReader()
        fake.base.place(visible: [page(4)], shown: [page(3), page(4)])
        let sut = fake.makeLink()

        sut.send(.turn(1))
        sut.send(.turn(-1))

        XCTAssertEqual(fake.calls, ["goToPage 5", "goToPage 2"])
    }

    func test_aTurnBackFromTheFirstSpreadGoesNowhere() {
        let fake = FakeReader()
        fake.base.place(visible: [page(2)], shown: [page(1), page(2)])
        let sut = fake.makeLink()

        sut.send(.turn(-1))

        XCTAssertEqual(fake.calls, [])
    }

    func test_withOnePageShownTheStateIsAsBefore() {
        var state = QuranHostState()

        state.place(visible: [page(10)], shown: [page(10)])

        XCTAssertEqual(state.page, 10)
        XCTAssertEqual(state.pages, [10])
        XCTAssertEqual(state.sura, page(10).startSura.suraNumber)
        XCTAssertEqual(state.suras, page(10).suras.map(\.suraNumber))
        XCTAssertEqual(state.juz, page(10).startJuz.juzNumber)
        XCTAssertEqual(state.quarter, page(10).quarter?.quarterNumber)
    }

    func test_whileThePagesAreNotThereOnlyBackRuns() {
        let fake = FakeReader()
        fake.noPages = true
        let sut = fake.makeLink()
        XCTAssertEqual(sut.state?.busy, .noPages)

        sut.send(.turn(1))
        sut.send(.toggleBookmark)
        sut.send(.back)

        XCTAssertEqual(fake.calls, ["back"])
    }

    func test_setTranslationTogglesOnlyWhenItDiffers() {
        let fake = FakeReader()
        let sut = fake.makeLink()

        sut.send(.setTranslation(false))
        XCTAssertEqual(fake.calls, [])

        sut.send(.setTranslation(true))
        XCTAssertEqual(fake.calls, ["toggleTranslation"])
    }

    func test_playShowsTheBarsAndAsksTheBanner() {
        let fake = FakeReader()
        let sut = fake.makeLink()

        sut.send(.play)

        XCTAssertEqual(fake.calls, ["showBars", "playFromBanner"])
    }

    func test_everyMenuItemRunsItsOwnClosure_andMoreCarriesTheAnchor() {
        let fake = FakeReader()
        let sut = fake.makeLink()
        let anchor = CGRect(x: 1, y: 2, width: 3, height: 4)

        for item in QuranHostMenuItem.allCases {
            sut.send(.menu(item, anchor: item == .more ? anchor : nil))
        }

        XCTAssertEqual(fake.menus.map(\.0), QuranHostMenuItem.allCases)
        XCTAssertEqual(fake.menus.last?.1, anchor)
        XCTAssertEqual(fake.menus.dropLast().compactMap(\.1), [])
    }

    func test_theOtherCommandsRunTheirFunctions() {
        let fake = FakeReader()
        let sut = fake.makeLink()

        [QuranHostCommand.goToPage(7), .showBars, .pause, .resume, .stop, .toggleBookmark, .toggleVoiceFollow, .setTheme(.sepia)]
            .forEach(sut.send)

        XCTAssertEqual(fake.calls, [
            "goToPage 7", "showBars", "pause", "resume", "stop", "toggleBookmark", "toggleVoiceFollow", "setTheme sepia",
        ])
    }

    func test_afterTheReaderIsGone_stateIsNilAndSendDoesNothing() async {
        let fake = FakeReader()
        let sut = fake.makeLink()
        var reported = 0
        sut.onState = { _ in reported += 1 }
        fake.gone = true

        sut.changed()
        await settle()
        sut.send(.back)

        XCTAssertNil(sut.state)
        XCTAssertEqual(fake.calls, [])
        XCTAssertEqual(reported, 0)
    }

    func test_dayToSepiaReportsANewThemeWithNoTraitChange() async {
        ThemeService.shared.themeStyle = ReadingMode.dayStyle
        ThemeService.shared.appearanceMode = .light
        let fake = FakeReader()
        fake.themeFromService = true
        let sut = fake.makeLink()
        var reported: [QuranHostTheme] = []
        sut.onState = { reported.append($0.theme) }
        sut.changed()
        await settle()

        ThemeService.shared.themeStyle = ReadingMode.sepiaStyle
        await settle()

        XCTAssertEqual(reported, [.day, .sepia])
    }

    func test_withTheRealAutoTurn_startingReportsBusyAutoTurnAndStoppingReportsNone() async {
        let settings = AutoTurnSettings()
        settings.save(smart: false, fixedSeconds: 90, fullPageSeconds: 105)
        defer { ["smart", "fixed_seconds", "full_page_seconds", "set_up"].forEach { UserDefaults.standard.removeObject(forKey: "auto_page_turn.\($0)") } }
        let fake = FakeReader()
        var controller: AutoTurnController?
        let sut = fake.makeLink { controller?.isActive ?? false }
        controller = AutoTurnController(host: AutoTurnHost(
            visiblePages: { [3] },
            turnToNextPage: { true },
            setChromeVisible: { _ in sut.changed() },
            isRecitationPlaying: { false },
            loadWordsPerPage: { nil },
            scrollPage: { _ in },
            showMessage: { _ in },
            presentSheet: { _ in }
        ), settings: settings)
        var reported: [QuranHostBusy] = []
        sut.onState = { reported.append($0.busy) }

        controller?.onStartRequested()
        await settle()
        controller?.stopQuietly()
        await settle()

        XCTAssertEqual(reported, [.autoTurn, .none])
    }

    // MARK: Private

    private var themeStyle: ThemeStyle!
    private var appearance: AppearanceMode!

    private func page(_ number: Int) -> Page {
        Page(quran: .hafsMadani1405, pageNumber: number)!
    }

    private func settle() async {
        try? await Task.sleep(nanoseconds: 30_000_000)
    }
}

@MainActor
private final class FakeReader {
    var base = QuranHostState()
    var autoTurn = false
    var voiceFollow = false
    var covered = false
    var noPages = false
    var gone = false
    var themeFromService = false
    private(set) var calls: [String] = []
    private(set) var menus: [(QuranHostMenuItem, CGRect?)] = []

    func makeLink(autoTurn active: (() -> Bool)? = nil) -> QuranHostReader {
        var host = QuranHostLinkHost(state: { [self] in
            guard !gone else { return nil }
            var state = base
            if themeFromService {
                state.theme = QuranHostTheme(ReadingMode(themeStyle: ThemeService.shared.themeStyle, isDark: false))
            }
            return state
        })
        host.isAutoTurnActive = { [self] in active?() ?? autoTurn }
        host.isVoiceFollowActive = { [self] in voiceFollow }
        host.isCovered = { [self] in covered }
        host.hasNoPages = { [self] in noPages }
        host.back = { [self] in calls.append("back") }
        host.goToPage = { [self] in calls.append("goToPage \($0)") }
        host.showBars = { [self] in calls.append("showBars") }
        host.playFromBanner = { [self] in calls.append("playFromBanner") }
        host.pause = { [self] in calls.append("pause") }
        host.resume = { [self] in calls.append("resume") }
        host.stop = { [self] in calls.append("stop") }
        host.toggleBookmark = { [self] in calls.append("toggleBookmark") }
        host.toggleTranslation = { [self] in calls.append("toggleTranslation") }
        host.toggleVoiceFollow = { [self] in calls.append("toggleVoiceFollow") }
        host.setTheme = { [self] in calls.append("setTheme \($0.rawValue)") }
        host.menu = { [self] in menus.append(($0, $1)) }
        return QuranHostReader(host: host)
    }
}
