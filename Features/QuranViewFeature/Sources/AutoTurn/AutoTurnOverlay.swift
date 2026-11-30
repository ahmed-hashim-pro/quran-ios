//
//  AutoTurnOverlay.swift
//  QuranEngine
//

import Localization
import NoorUI
import SwiftUI
import UIKit
import UIx

/// The views auto page turn lays over the page while it runs: the time line along the top, the Paused chip and
/// the control pill at the bottom. Each sits in its own view, so taps beside them still reach the page.
@MainActor
enum AutoTurnOverlayBuilder {
    struct Views {
        let timeLine: UIViewController
        let pausedChip: UIViewController
        let pill: UIViewController
    }

    static func build(controller: AutoTurnController) -> Views {
        let timeLine = host(AutoTurnTimeLine(controller: controller))
        timeLine.view.isUserInteractionEnabled = false
        // Not interactive: a tap on it reaches the page beneath, which carries on, as the chip says.
        let pausedChip = host(AutoTurnPausedChip())
        pausedChip.view.isUserInteractionEnabled = false
        let pill = host(AutoTurnPill(controller: controller).dynamicTypeSize(...DynamicTypeSize.accessibility2))
        return Views(timeLine: timeLine, pausedChip: pausedChip, pill: pill)
    }

    private static func host(_ view: some View) -> UIViewController {
        let viewController = UIHostingController(rootView: AnyView(view))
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

/// A gold line that fills over the page's time, from the reading side of the app's language.
struct AutoTurnTimeLine: View {
    @ObservedObject var controller: AutoTurnController
    @ScaledMetric private var height = 4.0

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Color.gray.opacity(0.12)
                Color.accentColor
                    .frame(width: geometry.size.width * controller.progress)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct AutoTurnPausedChip: View {
    var body: some View {
        Text(lAndroid("auto_turn_paused"))
            .font(.subheadline)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .readerChromeBackground()
    }
}

/// Play or pause, less time, the pace (which opens the speed sheet), more time, and stop.
struct AutoTurnPill: View {
    // MARK: Internal

    @ObservedObject var controller: AutoTurnController

    var body: some View {
        HStack(spacing: 2) {
            Button(action: controller.togglePause) {
                (controller.state == .running ? NoorSystemImage.pause : NoorSystemImage.play).image
                    .font(.title3)
                    .foregroundStyle(Color.onAccent)
                    .frame(width: playSize, height: playSize)
                    .background(Color.accentColor, in: Circle())
            }
            .accessibilityLabel(lAndroid(controller.state == .running ? "auto_turn_pause" : "auto_turn_resume"))

            iconButton(.minus, label: "auto_turn_less") { controller.nudge(-1) }

            Button(action: controller.showSheet) {
                VStack(spacing: 0) {
                    Text(AutoTurnSettings.clock(Int(controller.duration)))
                        .font(.headline.monospacedDigit())
                    HStack(spacing: 4) {
                        Text(controller.paceLabel)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        if controller.settings.smart {
                            Text(lAndroid("auto_turn_smart"))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .lineLimit(1)
                }
                .frame(minWidth: paceWidth, minHeight: buttonSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(controller.paceDescription)
            .accessibilityHint(lAndroid("auto_turn_change_speed"))

            iconButton(.plus, label: "auto_turn_more") { controller.nudge(1) }
            iconButton(.stop, label: "auto_turn_stop", action: controller.stopByUser)
        }
        .padding(6)
        .readerChromeBackground()
        .padding(.horizontal)
    }

    // MARK: Private

    @ScaledMetric private var playSize = 52.0
    @ScaledMetric private var buttonSize = 44.0
    @ScaledMetric private var paceWidth = 76.0

    private func iconButton(_ image: NoorSystemImage, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            image.image
                .font(.body.weight(.semibold))
                .frame(width: buttonSize, height: buttonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(lAndroid(label))
    }
}
