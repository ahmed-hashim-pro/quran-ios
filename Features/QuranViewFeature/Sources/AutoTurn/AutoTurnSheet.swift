//
//  AutoTurnSheet.swift
//  QuranEngine
//

import Localization
import NoorUI
import SwiftUI
import UIKit
import UIx

@MainActor
enum AutoTurnSheetBuilder {
    static func build(model: AutoTurnSheetModel) -> UIViewController {
        let viewController = UIHostingController(rootView: AutoTurnSheet(model: model))
        viewController.modalPresentationStyle = .pageSheet
        if let sheet = viewController.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        return viewController
    }
}

/// The speed sheet's draft: nothing is saved until Start, so closing it any other way keeps the old speed.
@MainActor
final class AutoTurnSheetModel: ObservableObject {
    struct Example: Identifiable {
        let page: Int
        let fullness: Double
        let seconds: Int

        var id: Int { page }
    }

    // MARK: Lifecycle

    init(controller: AutoTurnController, firstPage: Int, onClose: @escaping (_ started: Bool) -> Void) {
        self.controller = controller
        self.firstPage = firstPage
        self.onClose = onClose
        let settings = controller.settings
        smart = settings.smart
        fixedSeconds = settings.fixedSeconds
        fullPageSeconds = settings.fullPageSeconds
    }

    // MARK: Internal

    @Published var smart: Bool
    @Published private(set) var fixedSeconds: Int
    @Published private(set) var fullPageSeconds: Int

    var activeSeconds: Int {
        smart ? fullPageSeconds : fixedSeconds
    }

    var range: ClosedRange<Int> {
        smart ? AutoTurnSettings.fullPageRange : AutoTurnSettings.fixedRange
    }

    /// The current page and the two after it, with their share of a full page, in Smart only.
    var examples: [Example] {
        guard smart, controller.hasWordCounts else {
            return []
        }
        return (firstPage ..< firstPage + Self.examplePages)
            .filter { controller.fullness(of: $0) > 0 }
            .map { page in
                Example(
                    page: page,
                    fullness: controller.fullness(of: page),
                    seconds: controller.seconds(for: [page], smart: true, fixedSeconds: fixedSeconds, fullPageSeconds: fullPageSeconds)
                )
            }
    }

    func setActive(_ seconds: Int) {
        if smart {
            fullPageSeconds = AutoTurnSettings.clamp(seconds, AutoTurnSettings.fullPageRange)
        } else {
            fixedSeconds = AutoTurnSettings.clamp(seconds, AutoTurnSettings.fixedRange)
        }
    }

    func step(_ steps: Int) {
        setActive(activeSeconds + steps * AutoTurnSettings.stepSeconds)
    }

    func start() {
        controller.settings.save(smart: smart, fixedSeconds: fixedSeconds, fullPageSeconds: fullPageSeconds)
        started = true
    }

    func closed() {
        guard !isClosed else {
            return
        }
        isClosed = true
        onClose(started)
    }

    // MARK: Private

    private static let examplePages = 3

    private let controller: AutoTurnController
    private let firstPage: Int
    private let onClose: (Bool) -> Void
    private var started = false
    private var isClosed = false
}

/// My Stream's Android speed sheet: Smart or Fixed, and the time.
struct AutoTurnSheet: View {
    // MARK: Internal

    @ObservedObject var model: AutoTurnSheetModel

    var body: some View {
        ScrollView {
            VStack(spacing: spacing) {
                Text(lAndroid("auto_turn_sheet_title"))
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)

                Picker(lAndroid("auto_turn_sheet_title"), selection: $model.smart) {
                    Text(lAndroid("auto_turn_smart")).tag(true)
                    Text(lAndroid("auto_turn_fixed")).tag(false)
                }
                .pickerStyle(.segmented)

                Text(lAndroid(model.smart ? "auto_turn_smart_desc" : "auto_turn_fixed_desc"))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                value
                slider

                if !model.examples.isEmpty {
                    examples
                }

                Button {
                    model.start()
                    dismiss()
                } label: {
                    Text(lAndroid("auto_turn_start"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding()
        }
        .onDisappear { model.closed() }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @ScaledMetric private var spacing = 16.0
    @ScaledMetric private var valueSize = 36.0
    @ScaledMetric private var stepButtonSize = 48.0

    private var value: some View {
        HStack {
            stepButton(.minus, label: "auto_turn_less", steps: -1)
            Spacer()
            VStack(spacing: 2) {
                Text(AutoTurnSettings.clock(model.activeSeconds))
                    .font(.system(size: valueSize, weight: .bold).monospacedDigit())
                Text(lAndroid(model.smart ? "auto_turn_full_page" : "auto_turn_per_page"))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            stepButton(.plus, label: "auto_turn_more", steps: 1)
        }
    }

    private var slider: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { Double(model.activeSeconds) },
                    set: { model.setActive(Int($0.rounded())) }
                ),
                in: Double(model.range.lowerBound) ... Double(model.range.upperBound),
                step: Double(AutoTurnSettings.stepSeconds)
            )
            .accessibilityLabel(lAndroid("auto_turn_sheet_title"))
            .accessibilityValue(AutoTurnSettings.clock(model.activeSeconds))
            HStack {
                Text(AutoTurnSettings.clock(model.range.lowerBound))
                Spacer()
                Text(AutoTurnSettings.clock(model.range.upperBound))
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .accessibilityHidden(true)
        }
    }

    private var examples: some View {
        VStack(spacing: 8) {
            ForEach(model.examples) { example in
                HStack(spacing: 12) {
                    Text(lFormat("auto_turn_page_n", table: .android, NumberFormatter.shared.format(example.page)))
                        .font(.footnote)
                        .lineLimit(1)
                        .fixedSize()
                    ProgressView(value: example.fullness)
                    Text(AutoTurnSettings.clock(example.seconds))
                        .font(.footnote.monospacedDigit())
                        .foregroundColor(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func stepButton(_ image: NoorSystemImage, label: String, steps: Int) -> some View {
        Button {
            model.step(steps)
        } label: {
            image.image
                .font(.title3.weight(.semibold))
                .frame(width: stepButtonSize, height: stepButtonSize)
                .background(Color.secondarySystemFill, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(lAndroid(label))
    }
}
