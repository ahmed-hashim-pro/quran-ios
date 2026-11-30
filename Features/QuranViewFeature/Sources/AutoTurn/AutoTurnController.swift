//
//  AutoTurnController.swift
//  QuranEngine
//

import Combine
import Foundation
import Localization
import UIKit
import VLogging

/// What auto page turn needs from the reader that shows it.
@MainActor
struct AutoTurnHost {
    /// The page numbers on screen: one, or two side by side.
    var visiblePages: () -> [Int]
    /// Shows the next page; false when the last page is already showing.
    var turnToNextPage: () -> Bool
    var setChromeVisible: (Bool) -> Void
    var isRecitationPlaying: () -> Bool
    /// Glyphs on each page of the print, keyed by page number; nil when unknown.
    var loadWordsPerPage: () async -> [Int: Int]?
    /// Moves a page taller than the screen from its top (0) to its bottom (1).
    var scrollPage: (Double) -> Void
    var showMessage: (String) -> Void
    var presentSheet: (UIViewController) -> Void
    /// Auto turn is about to run: My Stream's voice follow stops, so only one turns the pages.
    var onStarting: () -> Void = {}
}

/// My Stream's Mushaf auto page turn, as its Android app's AutoTurnController: the page stays still and turns by
/// itself once its time is up. The reader owns the pages and the bars; this owns the timer, the time line, the
/// control pill and the speed sheet. Any page change, by its own turn or by hand, restarts the time.
@MainActor
final class AutoTurnController: ObservableObject {
    enum State {
        case idle
        case running
        case paused
    }

    // MARK: Lifecycle

    init(host: AutoTurnHost, settings: AutoTurnSettings = AutoTurnSettings()) {
        self.host = host
        self.settings = settings
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.stopQuietly() }
            .store(in: &cancellables)
    }

    // MARK: Internal

    let settings: AutoTurnSettings

    @Published private(set) var state = State.idle
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0

    var isActive: Bool { state != .idle }

    var progress: Double {
        duration <= 0 ? 0 : min(1, elapsed / duration)
    }

    var hasWordCounts: Bool {
        words != nil && fullPageWords > 0
    }

    /// The pill's pace: this page's time in Smart, the page time in Fixed.
    var paceDescription: String {
        lFormat("auto_turn_pace_a11y", table: .android, AutoTurnSettings.clock(Int(duration)), paceLabel)
    }

    var paceLabel: String {
        lAndroid(settings.smart ? "auto_turn_this_page" : "auto_turn_per_page")
    }

    /// From the More menu or the bar's button: the first time asks for a speed, then starts straight away.
    func onStartRequested() {
        guard !blockedByRecitation() else {
            return
        }
        if settings.isSetUp {
            start()
        } else {
            showSheet()
        }
    }

    /// A long press on the bar's button.
    func onChangeSpeedRequested() {
        guard !blockedByRecitation() else {
            return
        }
        showSheet()
    }

    /// The page was tapped. True when auto turn used the tap to pause or carry on.
    func onPageTapped() -> Bool {
        switch state {
        case .running:
            pause()
            return true
        case .paused:
            resume()
            return true
        case .idle:
            return false
        }
    }

    /// A new page is on screen, by this turn or by hand: its time starts from zero.
    func onPageShown() {
        guard state != .idle else {
            return
        }
        elapsed = 0
        updateDuration()
    }

    /// Back while running stops it and keeps the reader open on the page reached. True when it did.
    func onBackRequested() -> Bool {
        guard state != .idle else {
            return false
        }
        stopByUser()
        return true
    }

    /// A long press on an ayah holds the page until the reader carries on.
    func pauseIfRunning() {
        pause()
    }

    func onRecitationStarted() {
        if state != .idle {
            stop(message: lAndroid("auto_turn_recitation_stop"))
        }
    }

    /// Leaving the reader, the app going to the background, or switching to the translation view.
    func stopQuietly() {
        sheet?.dismiss(animated: true)
        if state != .idle {
            stop(message: nil)
        }
    }

    func togglePause() {
        if state == .running {
            pause()
        } else {
            resume()
        }
    }

    func nudge(_ steps: Int) {
        settings.nudge(steps)
        updateDuration()
        UIAccessibility.post(notification: .announcement, argument: paceDescription)
    }

    func stopByUser() {
        let page = host.visiblePages().max().map(NumberFormatter.shared.format) ?? ""
        stop(message: nil)
        host.showMessage(lFormat("auto_turn_stopped", table: .android, page))
    }

    func showSheet() {
        guard sheet == nil else {
            return
        }
        let wasRunning = state == .running
        pause()
        ensureWordCounts()
        let model = AutoTurnSheetModel(controller: self, firstPage: host.visiblePages().min() ?? 1) { [weak self] started in
            self?.sheetClosed(started: started, wasRunning: wasRunning)
        }
        sheetModel = model
        let sheet = AutoTurnSheetBuilder.build(model: model)
        self.sheet = sheet
        host.presentSheet(sheet)
    }

    /// Seconds the given pages stay up together with these settings.
    func seconds(for pages: [Int], smart: Bool, fixedSeconds: Int, fullPageSeconds: Int) -> Int {
        pages.reduce(0) { total, page in
            if smart {
                let words = words?[page] ?? 0
                return total + AutoTurnSettings.smartSeconds(fullPageSeconds: fullPageSeconds, words: words, fullPageWords: fullPageWords)
            }
            return total + fixedSeconds
        }
    }

    /// Text on a page against a full page, 0 when unknown, for the sheet's examples.
    func fullness(of page: Int) -> Double {
        guard let words, fullPageWords > 0, let count = words[page] else {
            return 0
        }
        return min(1, Double(count) / Double(fullPageWords))
    }

    /// The frame loop's step, and the tests' clock.
    func advance(by seconds: TimeInterval) {
        guard state == .running else {
            return
        }
        elapsed += seconds
        let progress = progress
        if progress >= Self.glideStart, progress <= Self.glideEnd + 0.05 {
            let t = min(1, (progress - Self.glideStart) / (Self.glideEnd - Self.glideStart))
            host.scrollPage(t * t * (3 - 2 * t))
        }
        if progress >= 1 {
            elapsed = 0
            if !host.turnToNextPage() {
                stop(message: lAndroid("auto_turn_end"))
            }
        }
    }

    // MARK: Private

    private static let frameInterval: UInt64 = 50_000_000
    /// A page taller than the screen holds its top half until here, then glides down by `glideEnd`.
    private static let glideStart = 0.4
    private static let glideEnd = 0.6

    private let host: AutoTurnHost
    private var cancellables: Set<AnyCancellable> = []
    private var frames: Task<Void, Never>?
    private var words: [Int: Int]?
    private var fullPageWords = 0
    private var loadingWords = false
    private weak var sheet: UIViewController?
    private weak var sheetModel: AutoTurnSheetModel?

    private func start() {
        host.onStarting()
        ensureWordCounts()
        elapsed = 0
        state = .running
        updateDuration()
        host.setChromeVisible(false)
        startFrames()
    }

    private func pause() {
        guard state == .running else {
            return
        }
        state = .paused
        frames?.cancel()
        UIAccessibility.post(notification: .announcement, argument: lAndroid("auto_turn_paused"))
    }

    private func resume() {
        guard state == .paused else {
            return
        }
        state = .running
        startFrames()
    }

    private func stop(message: String?) {
        state = .idle
        frames?.cancel()
        frames = nil
        elapsed = 0
        host.setChromeVisible(true)
        if let message {
            host.showMessage(message)
        }
    }

    private func startFrames() {
        frames?.cancel()
        frames = Task { [weak self] in
            var last = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.frameInterval)
                guard !Task.isCancelled, let self else {
                    return
                }
                let now = ProcessInfo.processInfo.systemUptime
                advance(by: now - last)
                last = now
            }
        }
    }

    private func sheetClosed(started: Bool, wasRunning: Bool) {
        sheet = nil
        sheetModel = nil
        if started {
            if state == .idle {
                start()
            } else {
                updateDuration()
                resume()
            }
        } else if wasRunning {
            resume()
        }
    }

    private func updateDuration() {
        duration = TimeInterval(seconds(
            for: host.visiblePages(),
            smart: settings.smart,
            fixedSeconds: settings.fixedSeconds,
            fullPageSeconds: settings.fullPageSeconds
        ))
    }

    /// Counts the text on each page once, off the main thread.
    private func ensureWordCounts() {
        guard words == nil, !loadingWords else {
            return
        }
        loadingWords = true
        Task { [weak self] in
            guard let self else {
                return
            }
            let counts = await host.loadWordsPerPage()
            loadingWords = false
            guard let counts else {
                logger.info("AutoTurn: no word counts for this print; Smart uses the full-page time")
                return
            }
            words = counts
            fullPageWords = AutoTurnSettings.fullPageWords(counts.values)
            if state != .idle {
                updateDuration()
            }
            sheetModel?.objectWillChange.send()
        }
    }

    private func blockedByRecitation() -> Bool {
        guard host.isRecitationPlaying() else {
            return false
        }
        host.showMessage(lAndroid("auto_turn_recitation_block"))
        return true
    }
}
