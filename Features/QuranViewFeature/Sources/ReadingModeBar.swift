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

    /// Beside the Tajweed button auto turn is its icon alone, as on Android.
    var labelsAutoTurn: Bool {
        !showsVoiceFollow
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

/// My Stream's Android reading bar between the page and the audio bar: Day, Sepia and Night, then the Tajweed button
/// and Auto turn. It takes the reader's system bar colours rather than Android's navy, and comes and goes with the
/// other bars.
struct ReadingModeBar: View {
    // MARK: Internal

    static let sidePadding = 8.0

    @ObservedObject var viewModel: ReadingModeBarViewModel

    var body: some View {
        controls
            .padding(.vertical, barPadding)
            .padding(.horizontal, Self.sidePadding)
            .frame(maxWidth: .infinity)
            .frame(maxWidth: maxWidth)
            .readerBarBackground()
    }

    // MARK: Private

    private static let smallerSizes: [DynamicTypeSize] = [.accessibility1, .xxxLarge, .xxLarge, .xLarge, .large]

    @ScaledMetric private var barPadding = 6.0
    @ScaledMetric private var maxWidth = 500.0

    @ViewBuilder private var controls: some View {
        if #available(iOS 16.0, *) {
            ViewThatFits(in: .horizontal) {
                ReadingModeControls(viewModel: viewModel, fit: .roomy)
                ReadingModeControls(viewModel: viewModel, fit: .compact)
                ReadingModeControls(viewModel: viewModel, fit: .tight)
                // Very large text gives way last, a size at a time, before a word is cut short.
                ForEach(Self.smallerSizes, id: \.self) { size in
                    ReadingModeControls(viewModel: viewModel, fit: .tight)
                        .dynamicTypeSize(...size)
                }
            }
        } else {
            ReadingModeControls(viewModel: viewModel, fit: UIScreen.main.bounds.width < 375 ? .tight : .compact)
        }
    }
}

/// How closely the bar's controls sit. As on Android the paddings give way before the text, which shrinks only
/// where the tightest is still too wide.
enum ReadingModeBarFit {
    case roomy
    case compact
    case tight

    // MARK: Internal

    var chipPadding: Double {
        switch self {
        case .roomy: 16
        case .compact: 12
        case .tight: 6
        }
    }

    var gap: Double {
        switch self {
        case .roomy: 10
        case .compact: 8
        case .tight: 6
        }
    }

    var pillPadding: Double {
        self == .tight ? 8 : 12
    }

    var iconGap: Double {
        self == .tight ? 4 : 6
    }
}

struct ReadingModeControls: View {
    // MARK: Internal

    @ObservedObject var viewModel: ReadingModeBarViewModel
    let fit: ReadingModeBarFit

    var body: some View {
        let selected = ReadingMode(themeStyle: viewModel.themeStyle, isDark: colorScheme == .dark)
        HStack(spacing: fit.gap * unit) {
            HStack(spacing: 4) {
                ForEach(ReadingMode.allCases, id: \.self) { mode in
                    chip(mode, isSelected: mode == selected)
                }
            }
            .padding(.horizontal, chipGroupPadding)
            .background(Color.tertiarySystemFill, in: Capsule())

            if viewModel.showsVoiceFollow {
                tajweedButton
            }
            if viewModel.showsAutoTurn {
                autoTurnButton
            }
        }
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme
    /// One point at the reader's text size.
    @ScaledMetric private var unit = 1.0
    @ScaledMetric private var chipHeight = 34.0
    @ScaledMetric private var chipGroupPadding = 4.0
    @ScaledMetric private var buttonHeight = 44.0

    /// A tap starts at once once a speed is chosen, a long press opens the speed sheet, as on Android.
    private var autoTurnButton: some View {
        pill(.autoTurn, label: viewModel.labelsAutoTurn ? lAndroid("auto_turn_button") : nil)
            .onTapGesture { viewModel.startAutoTurn() }
            .onLongPressGesture { viewModel.changeAutoTurnSpeed() }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(lAndroid(viewModel.labelsAutoTurn ? "auto_turn_button" : "auto_turn_menu"))
            .accessibilityAction { viewModel.startAutoTurn() }
            .accessibilityAction(named: lAndroid("auto_turn_change_speed")) { viewModel.changeAutoTurnSpeed() }
    }

    /// Android says Recite here on phones that cannot run the tajweed check; every iPhone and Mac that follows can.
    private var tajweedButton: some View {
        Button(action: viewModel.startVoiceFollow) {
            pill(.mic, label: lAndroid("voice_follow_pill_tajweed"))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(lAndroid("voice_follow_pill_tajweed_description"))
    }

    private func pill(_ icon: NoorSystemImage, label: String?) -> some View {
        HStack(spacing: fit.iconGap * unit) {
            icon.image
                .foregroundStyle(Color.accentColor)
            if let label {
                Text(label)
                    .font(.footnote.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .padding(.horizontal, label == nil ? 0 : fit.pillPadding * unit)
        .frame(minWidth: buttonHeight, minHeight: buttonHeight)
        .background(Color.tertiarySystemFill, in: Capsule())
        .contentShape(Capsule())
    }

    private func chip(_ mode: ReadingMode, isSelected: Bool) -> some View {
        Button {
            viewModel.select(mode)
        } label: {
            Text(mode.title)
                .font(.footnote.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(isSelected ? Color.onAccent : Color.secondary)
                .padding(.horizontal, fit.chipPadding * unit)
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
