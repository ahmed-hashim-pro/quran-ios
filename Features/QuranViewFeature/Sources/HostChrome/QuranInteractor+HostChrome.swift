//
//  QuranInteractor+HostChrome.swift
//  QuranEngine
//

import AudioBannerFeature
import CoreGraphics
import NoorUI
import QuranKit
import UIKit

extension QuranInteractor {
    /// With a host drawing the bars, the reader shows neither its navigation bar nor its reading modes.
    var isHostChromeOn: Bool {
        deps.hostChrome != nil
    }

    /// Back as the reader's own button runs it: a lesson, auto turn or voice follow first, then the reader closes.
    func onBackTapped() {
        if teachUsesBack() || autoTurnUsesBack() || voiceFollowUsesBack() {
            return
        }
        presenter?.closeReader()
    }

    /// The host is asked once, with the reader it talks to; the content can load again, which keeps it.
    func attachHostChromeIfNeeded() {
        guard let chrome = deps.hostChrome, hostLink == nil else {
            return
        }
        let link = QuranHostReader(host: hostLinkHost())
        hostLink = link
        chrome.attach(link)
    }

    /// The audio bar is built again whenever the content loads, so each new one is listened to.
    func bindHostAudio(to viewModel: AudioBannerViewModel) {
        hostLink?.audioCancellable = viewModel.hostAudioPublisher.sink { [weak self] audio in
            self?.hostLink?.audio = QuranHostAudio(audio)
            self?.hostLink?.changed()
        }
    }

    /// The bars hid or showed, for the host's `barsShown`.
    func barsVisibilityChanged(_ shown: Bool) {
        hostLink?.barsShown = shown
        hostLink?.changed()
    }

    /// The reader's theme reads the trait, so a change of it is a change of state.
    func hostTraitsChanged() {
        hostLink?.changed()
    }

    // MARK: Private

    private func hostLinkHost() -> QuranHostLinkHost {
        var host = QuranHostLinkHost(state: { [weak self] in self?.hostState() })
        host.isAutoTurnActive = { [weak self] in self?.autoTurn?.isActive ?? false }
        host.isVoiceFollowActive = { [weak self] in self?.isVoiceFollowActive ?? false }
        host.isCovered = { [weak self] in !(self?.readerAppeared ?? false) || self?.presenter?.presentedViewController != nil }
        host.hasNoPages = { [weak self] in self?.contentStatus != nil }
        host.back = { [weak self] in self?.onBackTapped() }
        host.goToPage = { [weak self] number in
            guard let self, let page = Page(quran: deps.quran, pageNumber: number) else { return }
            contentViewModel?.navigate(to: page)
        }
        host.showBars = { [weak self] in self?.presenter?.setAutoTurnChromeVisible(true) }
        host.playFromBanner = { [weak self] in self?.audioBanner?.playFromHost() }
        host.pause = { [weak self] in self?.audioBanner?.pauseRecitation() }
        host.resume = { [weak self] in self?.audioBanner?.resumeRecitation() }
        host.stop = { [weak self] in self?.audioBanner?.stopRecitation() }
        host.toggleBookmark = { [weak self] in self?.toggleBookmarkFromHost() }
        host.toggleTranslation = { [weak self] in self?.toggleQuranMode() }
        host.toggleVoiceFollow = { [weak self] in self?.deps.voiceFollow?.micTapped() }
        host.setTheme = { mode in ReadingMode(mode).apply(to: ThemeService.shared) }
        host.menu = { [weak self] item, anchor in self?.runMenuItem(item, anchor: anchor) }
        host.clearSelection = { [weak self] in self?.contentViewModel?.selectForHost(nil) }
        host.runAyah = { [weak self] action, anchor in self?.runAyah(action, anchor: anchor) }
        host.loadAyahText = { [weak self] verse in await self?.loadAyahText(verse) }
        return host
    }

    private func toggleBookmarkFromHost() {
        #if QURAN_SYNC
        onReadingBookmarkMenuTapped()
        #else
        Task { await toogleBookmark() }
        #endif
    }

    private func runMenuItem(_ item: QuranHostMenuItem, anchor: CGRect?) {
        switch item {
        case .goTo: onGoToTapped()
        case .search: onSearchTapped()
        case .autoTurn: onAutoTurnTapped()
        case .autoTurnSpeed: autoTurn?.onChangeSpeedRequested()
        case .voiceFollowSettings: onVoiceFollowSettingsTapped()
        case .teach: onTeachTapped()
        case .print: onMushafPrintTapped()
        case .translations: onTranslationsSelectionsTapped()
        case .themeSettings: onThemeSettingsTapped()
        case .audioManager: onAudioManagerTapped()
        case .help: onHelpTapped()
        case .more: onMoreBarButtonTapped(anchor: anchor)
        }
    }

    private func hostState() -> QuranHostState {
        let pages = visiblePages.sorted()
        var state = QuranHostState()
        state.page = pages.first?.pageNumber ?? 1
        state.pages = pages.map(\.pageNumber)
        state.pageCount = deps.quran.pages.count
        state.sura = pages.first?.startSura.suraNumber ?? 1
        state.suras = pages.flatMap(\.suras).map(\.suraNumber).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        state.juz = pages.first?.startJuz.juzNumber ?? 1
        state.quarter = pages.first?.quarter?.quarterNumber
        state.printName = readingPreferences.reading.printName() ?? ""
        state.translation = quranMode == .translation
        state.pageBookmarked = isPageBookmarked(pages)
        state.focus = isFocusModeOn
        state.barsShown = hostLink?.barsShown ?? true
        let isDark = presenter?.traitCollection.userInterfaceStyle == .dark
        state.theme = QuranHostTheme(ReadingMode(themeStyle: ThemeService.shared.themeStyle, isDark: isDark))
        state.audio = hostLink?.audio ?? .stopped
        state.available = availableFeatures()
        state.selection = hostSelection()
        return state
    }

    private func isPageBookmarked(_ pages: [Page]) -> Bool {
        #if QURAN_SYNC
        deps.annotationsObserver.latestReadingBookmark(at: pages.map(PlacedReadingBookmark.Placement.page)) != nil
        #else
        bookmarked(pages)
        #endif
    }

    private func availableFeatures() -> Set<QuranHostFeature> {
        let arabic = quranMode == .arabic
        let conditions: [(QuranHostFeature, Bool)] = [
            (.search, deps.searchBuilder != nil),
            (.print, deps.choosePrint != nil),
            (.audioManager, deps.audioDownloadsBuilder != nil),
            (.help, deps.openHelp != nil),
            (.autoTurn, autoTurn != nil && arabic),
            (.voiceFollow, isVoiceFollowAvailable && arabic),
            (.teach, isTeachFromPageAvailable),
        ]
        return Set(conditions.filter(\.1).map(\.0))
    }
}

private extension QuranHostAudio {
    init(_ audio: AudioBannerHostAudio) {
        switch audio {
        case .stopped: self = .stopped
        case .playing: self = .playing
        case .paused: self = .paused
        case .downloading: self = .downloading
        case .confirmingDownload: self = .confirmingDownload
        }
    }
}

private extension ReadingMode {
    init(_ theme: QuranHostTheme) {
        switch theme {
        case .day: self = .day
        case .sepia: self = .sepia
        case .night: self = .night
        }
    }
}
