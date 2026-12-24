//
//  QuranHostLink.swift
//  QuranEngine
//

import AyahMenuFeature
import Combine
import CoreGraphics
import NoorUI
import QuranKit
import QuranText

/// What the reader gives its host: one closure for each thing the host can read or do.
struct QuranHostLinkHost {
    /// Everything but `busy`; nil once the reader is gone.
    var state: () -> QuranHostState?
    var isAutoTurnActive: () -> Bool = { false }
    var isVoiceFollowActive: () -> Bool = { false }
    var isCovered: () -> Bool = { false }
    var hasNoPages: () -> Bool = { false }
    var back: () -> Void = {}
    var goToPage: (Int) -> Void = { _ in }
    var showBars: () -> Void = {}
    var playFromBanner: () -> Void = {}
    var pause: () -> Void = {}
    var resume: () -> Void = {}
    var stop: () -> Void = {}
    var toggleBookmark: () -> Void = {}
    var toggleTranslation: () -> Void = {}
    var toggleVoiceFollow: () -> Void = {}
    var setTheme: (QuranHostTheme) -> Void = { _ in }
    var menu: (QuranHostMenuItem, CGRect?) -> Void = { _, _ in }
    var clearSelection: @MainActor () -> Void = {}
    var runAyah: @MainActor (QuranHostAyahAction, CGRect?) -> Void = { _, _ in }
    var loadAyahText: @MainActor (AyahNumber) async -> QuranHostAyahText? = { _ in nil }
}

/// The reader a host talks to: the state it reads and the commands it sends. The reader keeps it, the host only
/// holds it weakly.
@MainActor
public final class QuranHostReader {
    // MARK: Lifecycle

    init(host: QuranHostLinkHost) {
        self.host = host
        themeCancellable = ThemeService.shared.themeStylePublisher
            .sink { [weak self] _ in self?.changed() }
    }

    // MARK: Public

    /// Nil once the reader is gone.
    public var state: QuranHostState? {
        guard var state = host.state() else {
            return nil
        }
        state.busy = busy
        return state
    }

    /// Told once for each change, a turn of the main loop after it.
    public var onState: ((QuranHostState) -> Void)?

    /// Told the selected ayah's text once it loads, and nil once nothing is selected.
    public var onAyahText: ((QuranHostAyahText?) -> Void)?

    public private(set) var ayahText: QuranHostAyahText?

    /// While the reader hides or covers its own bars only Back runs; once it is gone nothing does.
    public func send(_ command: QuranHostCommand) {
        guard let state else {
            return
        }
        guard state.busy == .none else {
            if command == .back {
                host.back()
            }
            return
        }
        switch command {
        case .back: host.back()
        case .goToPage(let page): host.goToPage(page)
        case .turn(let by): turn(by, from: state)
        case .showBars: host.showBars()
        case .play:
            host.showBars()
            host.playFromBanner()
        case .pause: host.pause()
        case .resume: host.resume()
        case .stop: host.stop()
        case .toggleBookmark: host.toggleBookmark()
        case .setTheme(let theme): host.setTheme(theme)
        case .setTranslation(let on):
            if on != state.translation {
                host.toggleTranslation()
            }
        case .toggleVoiceFollow: host.toggleVoiceFollow()
        case .menu(let item, let anchor): host.menu(item, anchor)
        case .clearSelection: host.clearSelection()
        case .ayah(let action, let anchor): host.runAyah(action, anchor)
        }
    }

    // MARK: Internal

    var audio = QuranHostAudio.stopped
    var barsShown = true
    var audioCancellable: AnyCancellable?
    var selectionCancellables: Set<AnyCancellable> = []
    /// The menu's actions for the selected ayah, built once per ayah and reading mode.
    var selectionActions: (verse: AyahNumber, mode: QuranMode, actions: AyahMenuActions)?

    /// Recomputes the state on the next turn of the main loop and reports it when it differs.
    func changed() {
        guard !isReportScheduled else {
            return
        }
        isReportScheduled = true
        Task { @MainActor [weak self] in
            self?.report()
        }
    }

    // MARK: Private

    private let host: QuranHostLinkHost
    private var themeCancellable: AnyCancellable?
    private var lastReported: QuranHostState?
    private var isReportScheduled = false
    private var ayahTextKey: AyahTextKey?

    private var busy: QuranHostBusy {
        if host.isAutoTurnActive() { return .autoTurn }
        if host.isVoiceFollowActive() { return .voiceFollow }
        if host.hasNoPages() { return .noPages }
        return host.isCovered() ? .covered : .none
    }

    private func report() {
        isReportScheduled = false
        guard let state, state != lastReported else {
            return
        }
        lastReported = state
        onState?(state)
        // Not only as one starts: a hold can select while it already runs.
        if state.selection != nil, state.busy == .autoTurn || state.busy == .voiceFollow {
            host.clearSelection()
        }
        loadAyahText(for: state.selection)
    }

    private func loadAyahText(for selection: QuranHostSelection?) {
        let key = selection.map { AyahTextKey(verse: $0.verse, translationIds: $0.translationIds) }
        guard key != ayahTextKey else {
            return
        }
        ayahTextKey = key
        ayahText = nil
        guard let key else {
            onAyahText?(nil)
            return
        }
        Task { @MainActor [weak self, load = host.loadAyahText] in
            let text = await load(key.verse)
            guard let self, ayahTextKey == key else {
                return
            }
            ayahText = text
            onAyahText?(text)
        }
    }

    private func turn(_ by: Int, from state: QuranHostState) {
        guard let edge = by > 0 ? state.pages.max() : state.pages.min() else {
            return
        }
        let page = edge + (by > 0 ? 1 : -1)
        if (1 ... state.pageCount).contains(page) {
            host.goToPage(page)
        }
    }
}

private struct AyahTextKey: Equatable {
    let verse: AyahNumber
    let translationIds: [Int]
}

extension QuranHostTheme {
    init(_ mode: ReadingMode) {
        switch mode {
        case .day: self = .day
        case .sepia: self = .sepia
        case .night: self = .night
        }
    }
}
