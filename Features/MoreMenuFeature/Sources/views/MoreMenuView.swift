//
//  MoreMenuView.swift
//
//
//  Created by Afifi, Mohamed on 9/5/21.
//

import Localization
import NoorUI
import QuranText
import SwiftUI
import UIKit
import UIx

struct MoreMenuView: View {
    @ObservedObject private var store: MoreMenuViewModel
    init(store: MoreMenuViewModel) {
        self.store = store
    }

    var body: some View {
        CocoaNavigationView(rootConfiguration: .init(navigationBarHidden: true)) {
            MoreMenuRootView(store: store)
        }
    }
}

private struct MoreMenuRootView: View {
    // MARK: Internal

    @ObservedObject var store: MoreMenuViewModel
    @Environment(\.navigator) var navigator: Navigator?

    var body: some View {
        PreferredContentSizeMatchesScrollView {
            ScrollView {
                VStack(spacing: 0) {
                    viewBasedOn(state.goTo) {
                        Button {
                            store.goTo()
                        } label: {
                            MoreMenuGoTo()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BackgroundHighlightingStyle())
                        .background(Color.systemBackground)

                        if state.search == .alwaysOff {
                            empty
                        }
                    }

                    viewBasedOn(state.search) {
                        if state.goTo != .alwaysOff {
                            divider
                                .background(Color.systemBackground)
                        }
                        Button {
                            store.openSearch()
                        } label: {
                            MoreMenuSearch()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BackgroundHighlightingStyle())
                        .background(Color.systemBackground)

                        empty
                    }

                    viewBasedOn(state.autoTurn, customCondition: store.mode == .arabic) {
                        Button {
                            store.startAutoTurn()
                        } label: {
                            MoreMenuAutoTurn()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BackgroundHighlightingStyle())
                        .background(Color.systemBackground)

                        empty
                    }

                    viewBasedOn(state.voiceFollow, customCondition: store.mode == .arabic) {
                        Button {
                            store.openVoiceFollowSettings()
                        } label: {
                            MoreMenuVoiceFollow()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BackgroundHighlightingStyle())
                        .background(Color.systemBackground)

                        empty
                    }

                    viewBasedOn(state.teach, customCondition: store.mode == .arabic) {
                        Button {
                            store.openTeach()
                        } label: {
                            MoreMenuTeach()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BackgroundHighlightingStyle())
                        .background(Color.systemBackground)

                        empty
                    }

                    viewBasedOn(state.focusMode) {
                        MoreMenuFocusMode(enabled: $store.focusModeEnabled)
                            .background(Color.systemBackground)
                        empty
                    }

                    viewBasedOn(state.mushafPrint) {
                        Button {
                            store.chooseMushafPrint()
                        } label: {
                            MoreMenuMushafPrint()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BackgroundHighlightingStyle())
                        .background(Color.systemBackground)

                        empty
                    }

                    viewBasedOn(state.mode) {
                        MoreMenuModeSelector(mode: $store.mode)
                    }

                    viewBasedOn(state.translationsSelection, customCondition: store.mode == .translation) {
                        Button {
                            store.selectTranslations()
                        } label: {
                            MoreMenuTranslationSelector()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BackgroundHighlightingStyle())
                        .background(Color.systemBackground)

                        empty
                    }

                    viewBasedOn(state.arabicText, customCondition: store.mode == .translation) {
                        MoreMenuArabicText(enabled: $store.showArabicText)
                            .background(Color.systemBackground)
                        empty
                    }

                    viewBasedOn(state.wordPointer, customCondition: store.mode == .arabic) {
                        MoreMenuWordPointer(enabled: $store.wordPointerEnabled)
                            .background(Color.systemBackground)
                        if store.wordPointerEnabled {
                            divider
                                .background(Color.systemBackground)
                            Button {
                                showWordPointerSelection()
                            } label: {
                                MoreMenuWordPointerType(type: store.wordPointerType)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(BackgroundHighlightingStyle())
                            .background(Color.systemBackground)
                        }
                        empty
                    }

                    viewBasedOn(state.linePageDisplay, customCondition: store.mode == .arabic) {
                        MoreMenuLinePageDisplay(
                            showDividers: $store.showLinePageDividers,
                            showSidelines: $store.showLinePageSidelines
                        )
                        .background(Color.systemBackground)
                        empty
                    }

                    #if QURAN_SYNC
                    viewBasedOn(state.ayahIndicators) {
                        MoreMenuAyahIndicators(visibility: $store.indicatorVisibility)
                            .background(Color.systemBackground)
                        empty
                    }
                    #endif

                    viewBasedOn(state.orientation, customCondition: store.mode == .arabic) {
                        MoreMenuDeviceRotation()
                            .disabled(store.orientationLocked && isVisible(state.orientationLock, customCondition: true))
                            .background(Color.systemBackground)
                        if isVisible(state.orientationLock, customCondition: true) {
                            divider
                                .background(Color.systemBackground)
                        } else {
                            empty
                        }
                    }

                    viewBasedOn(state.orientationLock) {
                        MoreMenuOrientationLock(locked: $store.orientationLocked, landscape: $store.landscapeOrientation)
                            .background(Color.systemBackground)
                        empty
                    }

                    viewBasedOn(state.twoPages) {
                        MoreMenuTwoPages(enabled: $store.twoPagesEnabled)
                            .background(Color.systemBackground)
                        empty
                    }

                    viewBasedOn(state.splitPageAndTranslation) {
                        MoreMenuSplitPage(enabled: $store.splitPageAndTranslation, available: store.twoPagesEnabled)
                            .background(Color.systemBackground)
                        empty
                    }

                    viewBasedOn(state.verticalScrolling) {
                        MoreMenuVerticalScrolling(enabled: $store.verticalScrollingEnabled)
                    }

                    viewBasedOn(state.markerPopups) {
                        MoreMenuMarkerPopups(enabled: $store.markerPopupsEnabled)
                            .background(Color.systemBackground)
                        divider
                            .background(Color.systemBackground)
                        MoreMenuPageInfo(enabled: $store.pageInfoEnabled)
                            .background(Color.systemBackground)
                        empty
                    }

                    viewBasedOn(state.audioManager) {
                        Button {
                            store.openAudioManager()
                        } label: {
                            MoreMenuAudioManager()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BackgroundHighlightingStyle())
                        .background(Color.systemBackground)

                        empty
                    }

                    viewBasedOn(state.theme) {
                        MoreMenuThemeSettingsMenuItem(
                            showFontSize: isVisible(state.fontSize, customCondition: store.mode == .translation),
                            showArabicFontSize: store.showArabicText,
                            openAdvancedOptions: isVisible(state.advancedOptions, customCondition: true)
                                ? { store.openAdvancedOptions() }
                                : nil
                        )
                    }

                    viewBasedOn(state.help) {
                        if state.theme != .alwaysOff {
                            empty
                        }
                        Button {
                            store.openHelp()
                        } label: {
                            MoreMenuHelp()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BackgroundHighlightingStyle())
                        .background(Color.systemBackground)
                    }
                }
            }
        }
    }

    // MARK: Private

    private var state: MoreMenuControlsState {
        store.state
    }

    private var empty: some View {
        VStack {
            MoreMenuEmpty()
        }
    }

    private var divider: some View {
        Divider()
            .padding(.leading)
    }

    @ViewBuilder
    private func viewBasedOn(
        _ state: ConfigState,
        customCondition: Bool = true,
        @ViewBuilder content: () -> some View
    ) -> some View {
        switch state {
        case .alwaysOff:
            EmptyView()
        case .alwaysOn:
            content()
        case .conditional:
            if customCondition {
                content()
            }
        }
    }

    private func isVisible(_ state: ConfigState, customCondition: Bool) -> Bool {
        switch state {
        case .alwaysOff:
            return false
        case .alwaysOn:
            return true
        case .conditional:
            return customCondition
        }
    }

    private func showWordPointerSelection() {
        navigator?.push(configuration: .init(backgroundColor: .systemBackground)) {
            WordPointerSelection(store: store)
        }
    }
}

private struct WordPointerSelection: View {
    // MARK: Internal

    @ObservedObject var store: MoreMenuViewModel
    @Environment(\.navigator) var navigator: Navigator?

    var body: some View {
        SingleChoiceSelectorView(
            sections: [SingleChoiceSection(items: [WordTextType.translation, .transliteration])],
            selected: selected,
            itemText: { $0.localizedName }
        )
    }

    // MARK: Private

    private var selected: Binding<WordTextType?> {
        Binding(get: {
            store.wordPointerType
        }, set: { value in
            if let value {
                store.wordPointerType = value
                navigator?.pop()
            }
        })
    }
}
