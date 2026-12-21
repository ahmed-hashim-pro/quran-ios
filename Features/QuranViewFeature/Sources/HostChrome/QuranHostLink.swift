//
//  QuranHostLink.swift
//  QuranEngine
//

import Combine
import CoreGraphics
import NoorUI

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
        }
    }

    // MARK: Internal

    var audio = QuranHostAudio.stopped
    var barsShown = true
    var audioCancellable: AnyCancellable?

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

extension QuranHostTheme {
    init(_ mode: ReadingMode) {
        switch mode {
        case .day: self = .day
        case .sepia: self = .sepia
        case .night: self = .night
        }
    }
}
