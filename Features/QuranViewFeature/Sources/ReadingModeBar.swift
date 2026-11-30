//
//  ReadingModeBar.swift
//  QuranEngine
//

import Combine
import Localization
import NoorUI
import QuranText
import QuranTextKit
import SwiftUI
import UIKit
import UIx
import VLogging

/// My Stream's voice follow mic on the reading bar.
@MainActor
struct ReadingModeBarVoiceFollow {
    /// The console allows it and the print suits it.
    var isAvailable: () -> Bool
    var tapped: () -> Void
}

@MainActor
enum ReadingModeBarBuilder {
    static func build(autoTurn: AutoTurnController? = nil, voiceFollow: ReadingModeBarVoiceFollow? = nil) -> UIViewController {
        let viewModel = ReadingModeBarViewModel(themeService: .shared, autoTurn: autoTurn, voiceFollow: voiceFollow)
        // The bar sits over the page's foot, so it stops growing before it crowds it.
        let view = ReadingModeBar(viewModel: viewModel)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        let viewController = UIHostingController(rootView: view)
        viewController.view.backgroundColor = nil
        if #available(iOS 16.0, *) {
            viewController.sizingOptions = .intrinsicContentSize
        }
        if #available(iOS 16.4, *) {
            viewController.safeAreaRegions = []
        }
        return viewController
    }
}

@MainActor
final class ReadingModeBarViewModel: ObservableObject {
    // MARK: Lifecycle

    init(
        themeService: ThemeService,
        autoTurn: AutoTurnController? = nil,
        voiceFollow: ReadingModeBarVoiceFollow? = nil,
        contentStatePreferences: QuranContentStatePreferences = .shared
    ) {
        self.themeService = themeService
        self.autoTurn = autoTurn
        self.voiceFollow = voiceFollow
        themeStyle = themeService.themeStyle
        quranMode = contentStatePreferences.quranMode
        themeService.themeStylePublisher
            .sink { [weak self] in self?.themeStyle = $0 }
            .store(in: &cancellables)
        contentStatePreferences.$quranMode
            .sink { [weak self] in self?.quranMode = $0 }
            .store(in: &cancellables)
    }

    // MARK: Internal

    @Published private(set) var themeStyle: ThemeStyle

    /// My Stream's Android offers auto turn for Mushaf pages only, not the translation view.
    var showsAutoTurn: Bool {
        autoTurn != nil && quranMode == .arabic
    }

    /// Voice follow too is for Mushaf pages only, and only on prints whose text it can follow.
    var showsVoiceFollow: Bool {
        quranMode == .arabic && voiceFollow?.isAvailable() == true
    }

    func startVoiceFollow() {
        logger.info("Reading mode bar: voice follow tapped")
        voiceFollow?.tapped()
    }

    func select(_ mode: ReadingMode) {
        logger.info("Reading mode bar: \(mode) tapped")
        mode.apply(to: themeService)
    }

    func startAutoTurn() {
        logger.info("Reading mode bar: auto turn tapped")
        autoTurn?.onStartRequested()
    }

    func changeAutoTurnSpeed() {
        logger.info("Reading mode bar: auto turn long pressed")
        autoTurn?.onChangeSpeedRequested()
    }

    // MARK: Private

    @Published private var quranMode: QuranMode
    private let themeService: ThemeService
    private let autoTurn: AutoTurnController?
    private let voiceFollow: ReadingModeBarVoiceFollow?
    private var cancellables: Set<AnyCancellable> = []
}

/// My Stream's Android reading bar between the page and the audio bar: Day, Sepia and Night, then Auto turn. It
/// takes the reader's system bar colours rather than Android's navy, and comes and goes with the other bars.
struct ReadingModeBar: View {
    // MARK: Internal

    @ObservedObject var viewModel: ReadingModeBarViewModel

    var body: some View {
        let selected = ReadingMode(themeStyle: viewModel.themeStyle, isDark: colorScheme == .dark)
        HStack(spacing: groupSpacing) {
            HStack(spacing: 4) {
                ForEach(ReadingMode.allCases, id: \.self) { mode in
                    chip(mode, isSelected: mode == selected)
                }
            }
            .padding(.horizontal, chipGroupPadding)
            .background(Color.tertiarySystemFill, in: Capsule())
            // The chips keep their size on a narrow phone; Auto turn's label gives way first.
            .layoutPriority(1)

            if viewModel.showsAutoTurn {
                autoTurnButton
            }
            if viewModel.showsVoiceFollow {
                voiceFollowButton
            }
        }
        .padding(.vertical, barPadding)
        .frame(maxWidth: .infinity)
        .frame(maxWidth: maxWidth)
        .readerBarBackground()
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric private var chipHeight = 34.0
    @ScaledMetric private var chipPadding = 16.0
    @ScaledMetric private var chipGroupPadding = 4.0
    @ScaledMetric private var groupSpacing = 10.0
    @ScaledMetric private var barPadding = 6.0
    @ScaledMetric private var buttonHeight = 44.0
    @ScaledMetric private var maxWidth = 500.0

    /// A tap starts at once once a speed is chosen, a long press opens the speed sheet, as on Android.
    private var autoTurnButton: some View {
        HStack(spacing: 6) {
            NoorSystemImage.autoTurn.image
                .foregroundStyle(Color.accentColor)
            Text(lAndroid("auto_turn_button"))
                .font(.footnote.weight(.bold))
                .lineLimit(1)
                // with the mic beside it on a narrow phone, the label shrinks a little before it is cut
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: buttonHeight)
        .background(Color.tertiarySystemFill, in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { viewModel.startAutoTurn() }
        .onLongPressGesture { viewModel.changeAutoTurnSpeed() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(lAndroid("auto_turn_button"))
        .accessibilityAction { viewModel.startAutoTurn() }
        .accessibilityAction(named: lAndroid("auto_turn_change_speed")) { viewModel.changeAutoTurnSpeed() }
    }

    /// Icon only, as on Android.
    private var voiceFollowButton: some View {
        Button(action: viewModel.startVoiceFollow) {
            NoorSystemImage.mic.image
                .foregroundStyle(Color.accentColor)
                .frame(width: buttonHeight, height: buttonHeight)
                .background(Color.tertiarySystemFill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(lAndroid("voice_follow_button"))
    }

    private func chip(_ mode: ReadingMode, isSelected: Bool) -> some View {
        Button {
            viewModel.select(mode)
        } label: {
            Text(mode.title)
                .font(.footnote.weight(.bold))
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color.onAccent : Color.secondary)
                .padding(.horizontal, chipPadding)
                .frame(minHeight: chipHeight)
                .background(isSelected ? Color.accentColor : Color.clear, in: Capsule())
                // Inside the label, so the group's whole height takes the tap.
                .padding(.vertical, chipGroupPadding)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
