import QuranKit
import XCTest
@testable import QuranTextKit
@testable import QuranViewFeature

@MainActor
final class QuranHostSelectionTests: XCTestCase {
    // MARK: Internal

    func testTapRule() {
        XCTAssertEqual(QuranHostTap.on(first, selected: nil), .select(first))
        XCTAssertEqual(QuranHostTap.on(second, selected: first), .select(second))
        XCTAssertEqual(QuranHostTap.on(first, selected: first), .clear)
        XCTAssertEqual(QuranHostTap.on(nil, selected: first), .clear)
        XCTAssertEqual(QuranHostTap.on(nil, selected: nil), .unused)
    }

    func testStateCarriesTheSelection() {
        let fake = FakeReader()
        fake.base.selection = selection(second, actions: [.play, .menu], translationIds: [3])
        let sut = fake.makeLink()

        XCTAssertEqual(sut.state?.selection?.sura, 2)
        XCTAssertEqual(sut.state?.selection?.ayah, 2)
        XCTAssertEqual(sut.state?.selection?.page, second.page.pageNumber)
        XCTAssertEqual(sut.state?.selection?.actions, [.play, .menu])
        XCTAssertEqual(sut.state?.selection?.translationIds, [3])
    }

    func testTheSelectionReportsTheShownPageThatDrawsIt() {
        let split = AyahNumber(quran: .hafsShemerly, sura: 2, ayah: 16)!
        XCTAssertEqual(split.page.pageNumber, 4)
        let drawn = Page(quran: .hafsShemerly, pageNumber: 3)!

        let sut = QuranHostSelection(verse: split, page: drawn, actions: [], translationIds: [])

        XCTAssertEqual(sut.page, 3)
    }

    func testBusyClearsTheSelection() async {
        for busy in [QuranHostBusy.autoTurn, .voiceFollow] {
            let fake = FakeReader()
            fake.base.selection = selection(first)
            let sut = fake.makeLink()
            sut.changed()
            await settle()
            XCTAssertEqual(fake.calls, [], "\(busy)")

            fake.autoTurn = busy == .autoTurn
            fake.voiceFollow = busy == .voiceFollow
            sut.changed()
            await settle()
            sut.changed()
            await settle()

            XCTAssertEqual(fake.calls, ["clearSelection"], "\(busy)")
        }

        let fake = FakeReader()
        fake.base.selection = selection(first)
        fake.covered = true
        let sut = fake.makeLink()
        sut.changed()
        await settle()
        XCTAssertEqual(fake.calls, [])
    }

    func testASelectionMadeWhileBusyIsCleared() async {
        for busy in [QuranHostBusy.autoTurn, .voiceFollow, .covered] {
            let fake = FakeReader()
            fake.autoTurn = busy == .autoTurn
            fake.voiceFollow = busy == .voiceFollow
            fake.covered = busy == .covered
            let sut = fake.makeLink()
            sut.changed()
            await settle()
            XCTAssertEqual(fake.calls, [], "\(busy)")

            fake.base.selection = selection(first)
            sut.changed()
            await settle()

            XCTAssertEqual(fake.calls, busy == .covered ? [] : ["clearSelection"], "\(busy)")
        }
    }

    func testAyahCommandsWaitWhileBusy() {
        for busy in [QuranHostBusy.autoTurn, .voiceFollow, .covered, .noPages] {
            let fake = FakeReader()
            fake.autoTurn = busy == .autoTurn
            fake.voiceFollow = busy == .voiceFollow
            fake.covered = busy == .covered
            fake.noPages = busy == .noPages
            let sut = fake.makeLink()

            sut.send(.clearSelection)
            QuranHostAyahAction.allCases.forEach { sut.send(.ayah($0, anchor: nil)) }

            XCTAssertEqual(fake.calls, [], "\(busy)")
        }
    }

    func testClearSelectionAndAyahReachTheHost() {
        let fake = FakeReader()
        let sut = fake.makeLink()
        let anchor = CGRect(x: 1, y: 2, width: 3, height: 4)

        sut.send(.clearSelection)
        sut.send(.ayah(.menu, anchor: anchor))
        sut.send(.ayah(.copy, anchor: nil))

        XCTAssertEqual(fake.calls, ["clearSelection", "runAyah menu", "runAyah copy"])
        XCTAssertEqual(fake.anchors, [anchor, nil])
    }

    func testAyahTextLoadsForTheSelection() async {
        let fake = FakeReader()
        let sut = fake.makeLink()
        var reported: [QuranHostAyahText?] = []
        sut.onAyahText = { reported.append($0) }
        sut.changed()
        await settle()
        XCTAssertEqual(reported, [])

        fake.base.selection = selection(first)
        sut.changed()
        await settle()
        // A change elsewhere does not load the text again.
        fake.base.page = 6
        sut.changed()
        await settle()

        XCTAssertEqual(fake.loads, [first])
        XCTAssertEqual(reported, [text(first)])
        XCTAssertEqual(sut.ayahText, text(first))

        fake.base.selection = nil
        sut.changed()
        await settle()

        XCTAssertEqual(reported, [text(first), nil])
        XCTAssertNil(sut.ayahText)
    }

    func testLateAyahTextIsDropped() async {
        let fake = FakeReader()
        fake.holdsLoads = true
        let sut = fake.makeLink()
        var reported: [QuranHostAyahText?] = []
        sut.onAyahText = { reported.append($0) }

        fake.base.selection = selection(first)
        sut.changed()
        await settle()
        fake.base.selection = selection(second)
        sut.changed()
        await settle()
        fake.finishLoad(second, with: text(second))
        await settle()
        fake.finishLoad(first, with: text(first))
        await settle()

        XCTAssertEqual(reported, [text(second)])
        XCTAssertEqual(sut.ayahText, text(second))
    }

    func testAyahTextReloadsWhenTheTranslationsChange() async {
        let fake = FakeReader()
        let sut = fake.makeLink()
        fake.base.selection = selection(first, translationIds: [1])
        sut.changed()
        await settle()

        fake.base.selection = selection(first, translationIds: [1, 2])
        sut.changed()
        await settle()

        XCTAssertEqual(fake.loads, [first, first])
    }

    func testAFailedLoadSaysItFailed() {
        let result = QuranHostAyahText.make(for: second, study: nil, showsArabic: true)

        XCTAssertTrue(result.failed)
        XCTAssertNil(result.arabic)
        XCTAssertEqual(result.translations, [])
    }

    func testALoadedTextHasNotFailed() {
        let result = QuranHostAyahText.make(for: first, study: study(translations: []), showsArabic: true)

        XCTAssertFalse(result.failed)
    }

    func testNoArabicWhenTheReadingCannotShareText() {
        let study = study(translations: [translation(rightToLeft: false)])

        XCTAssertEqual(QuranHostAyahText.make(for: first, study: study, showsArabic: true).arabic, "نص تجريبي")
        let hidden = QuranHostAyahText.make(for: first, study: study, showsArabic: false)
        XCTAssertNil(hidden.arabic)
        XCTAssertEqual(hidden.translations.map(\.text), ["نص تجريبي"])
    }

    func testTranslationsKeepTheirDirection() {
        let study = study(translations: [translation(rightToLeft: true), translation(rightToLeft: false)])

        let result = QuranHostAyahText.make(for: first, study: study, showsArabic: true)

        XCTAssertEqual(result.translations.map(\.rightToLeft), [true, false])
    }

    /// The iPhone builds no link; this is the state it would have had.
    func testNoHostChromeNoSelection() async {
        let fake = FakeReader()
        let sut = fake.makeLink()
        var reported = 0
        sut.onAyahText = { _ in reported += 1 }

        sut.changed()
        await settle()

        XCTAssertNil(sut.state?.selection)
        XCTAssertNil(sut.ayahText)
        XCTAssertEqual(reported, 0)
        XCTAssertEqual(fake.loads, [])
        XCTAssertEqual(fake.calls, [])
    }

    // MARK: Private

    private var first: AyahNumber { AyahNumber(quran: .hafsMadani1405, sura: 2, ayah: 1)! }
    private var second: AyahNumber { AyahNumber(quran: .hafsMadani1405, sura: 2, ayah: 2)! }

    private func selection(
        _ verse: AyahNumber,
        actions: Set<QuranHostAyahAction> = [.play],
        translationIds: [Int] = []
    ) -> QuranHostSelection {
        QuranHostSelection(verse: verse, page: verse.page, actions: actions, translationIds: translationIds)
    }

    private func text(_ verse: AyahNumber) -> QuranHostAyahText {
        FakeReader.text(verse)
    }

    private func study(translations: [ShareableVerseTranslation]) -> ShareableVerseStudy {
        ShareableVerseStudy(verse: first, arabic: "نص تجريبي", translations: translations)
    }

    private func translation(rightToLeft: Bool) -> ShareableVerseTranslation {
        ShareableVerseTranslation(name: "name", languageCode: "xx", text: "نص تجريبي", isRightToLeft: rightToLeft)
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
    var holdsLoads = false
    private(set) var calls: [String] = []
    private(set) var anchors: [CGRect?] = []
    private(set) var loads: [AyahNumber] = []

    static func text(_ verse: AyahNumber) -> QuranHostAyahText {
        QuranHostAyahText(sura: verse.sura.suraNumber, ayah: verse.ayah, arabic: "arabic \(verse.ayah)", translations: [], failed: false)
    }

    func finishLoad(_ verse: AyahNumber, with text: QuranHostAyahText?) {
        held.removeValue(forKey: verse)?.resume(returning: text)
    }

    func makeLink() -> QuranHostReader {
        var host = QuranHostLinkHost(state: { [self] in base })
        host.isAutoTurnActive = { [self] in autoTurn }
        host.isVoiceFollowActive = { [self] in voiceFollow }
        host.isCovered = { [self] in covered }
        host.hasNoPages = { [self] in noPages }
        host.clearSelection = { [self] in calls.append("clearSelection") }
        host.runAyah = { [self] action, anchor in
            calls.append("runAyah \(action.rawValue)")
            anchors.append(anchor)
        }
        host.loadAyahText = { [self] verse in
            loads.append(verse)
            guard holdsLoads else { return Self.text(verse) }
            return await withCheckedContinuation { held[verse] = $0 }
        }
        return QuranHostReader(host: host)
    }

    private var held: [AyahNumber: CheckedContinuation<QuranHostAyahText?, Never>] = [:]
}
