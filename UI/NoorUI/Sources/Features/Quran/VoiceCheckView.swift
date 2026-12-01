//
//  VoiceCheckView.swift
//  QuranEngine
//

import QuranAnnotations
import QuranGeometry
import QuranKit
import SwiftUI

/// My Stream's voice follow checking a recitation, laid out on one page image as its Android CheckOverlay does: a
/// mark on each word not heard clearly (in a colour of its own for a tajweed remark), and the lines ahead hidden. A
/// hidden line is simply not drawn, so the page's own paper shows there, with a faint dashed rule where its text
/// would be; the line being pressed shows until the finger lifts. A word coming into view fades in, as does a mark.
struct VoiceCheckPlacement: Equatable {
    /// One of a word's boxes: a print can box a word in parts.
    struct Part: Hashable {
        let word: Word
        let index: Int
    }

    struct Mark: Identifiable, Equatable {
        let id: Part
        let frame: CGRect
        let tajweed: Bool
    }

    /// A hidden word's area: its own width, and the whole height of its line.
    struct Cover: Identifiable, Equatable {
        let id: Part
        let frame: CGRect
    }

    struct Rule: Identifiable, Equatable {
        let id: Int
        let from: CGPoint
        let to: CGPoint
    }

    let marks: [Mark]
    let covers: [Cover]
    let rules: [Rule]

    init(check: VoiceCheckOverlay, frames: WordFrameCollection, scale: WordFrameScale) {
        var marks: [Mark] = []
        var hiddenByLine: [Int: [(part: Part, frame: WordFrame)]] = [:]
        var parts: [Word: Int] = [:]
        for frame in frames.frames {
            let part = Part(word: frame.word, index: parts[frame.word, default: 0])
            parts[frame.word] = part.index + 1
            let missed = check.marks.contains(frame.word)
            if missed || check.tajweedMarks.contains(frame.word) {
                marks.append(Mark(id: part, frame: frame.rect.scaled(by: scale), tajweed: !missed))
            }
            if check.hides(frame.word) {
                hiddenByLine[frame.line, default: []].append((part, frame))
            }
        }
        self.marks = marks

        let peekLine = check.peek.flatMap { frames.wordFrameForWord($0)?.line }
        let lines = hiddenByLine.keys.sorted()
        let unions = lines.map { line in
            hiddenByLine[line]!.map { $0.frame.rect.scaled(by: scale) }.reduce(CGRect.null) { $0.union($1) }
        }
        var covers: [Cover] = []
        var rules: [Rule] = []
        for (i, line) in lines.enumerated() where line != peekLine {
            let union = unions[i]
            let padded = union.insetBy(dx: -Self.hidePad, dy: -Self.hidePad)
            let height = padded.height
            let top = padded.minY - height * Self.hideAbove
            // down to the next hidden line, so nothing shows between two of them
            var bottom = padded.maxY + height * Self.hideBelow
            if i + 1 < lines.count {
                let next = unions[i + 1].insetBy(dx: -Self.hidePad, dy: -Self.hidePad)
                let nextTop = next.minY - next.height * Self.hideAbove
                if nextTop - padded.maxY < height {
                    bottom = nextTop
                }
            }
            for (part, frame) in hiddenByLine[line]! {
                let word = frame.rect.scaled(by: scale)
                covers.append(Cover(
                    id: part,
                    frame: CGRect(x: word.minX - Self.hidePad, y: top, width: word.width + 2 * Self.hidePad, height: bottom - top)
                ))
            }
            rules.append(Rule(id: line, from: CGPoint(x: union.minX, y: union.maxY - 2), to: CGPoint(x: union.maxX, y: union.maxY - 2)))
        }
        self.covers = covers
        self.rules = rules
    }

    static let hidePad: CGFloat = 4
    /// Of a line's height, hidden above and below its words' boxes: the print's boxes take in the harakat above a
    /// line but not the letters that reach below it.
    static let hideAbove: CGFloat = 0.05
    static let hideBelow: CGFloat = 0.35
}

extension View {
    /// Leaves the hidden lines of `placement` undrawn and draws its rules and marks over the page.
    func voiceCheck(_ placement: VoiceCheckPlacement?) -> some View {
        modifier(VoiceCheckModifier(placement: placement))
    }
}

private struct VoiceCheckModifier: ViewModifier {
    let placement: VoiceCheckPlacement?

    func body(content: Content) -> some View {
        if let placement {
            content
                .mask(alignment: .topLeading) { mask(placement) }
                .overlay(alignment: .topLeading) { drawing(placement) }
        } else {
            content
        }
    }

    // MARK: Private

    @Environment(\.themeStyle) private var themeStyle
    @Environment(\.themeColorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var night: Bool {
        colorScheme == .dark || themeStyle == .quiet
    }

    private var fade: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.18)
    }

    /// The page with each hidden word's area cut out of it.
    private func mask(_ placement: VoiceCheckPlacement) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
            ForEach(placement.covers) { cover in
                Path(cover.frame)
                    .fill(Color.black)
                    .blendMode(.destinationOut)
                    .transition(.opacity)
            }
        }
        .compositingGroup()
        .environment(\.layoutDirection, .leftToRight)
        .animation(fade, value: placement.covers.map(\.id))
    }

    private func drawing(_ placement: VoiceCheckPlacement) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(placement.rules) { rule in
                Path { path in
                    path.move(to: rule.from)
                    path.addLine(to: rule.to)
                }
                .stroke(night ? Self.ruleNight : Self.ruleDay, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            }
            ForEach(placement.marks) { mark in
                let color = mark.tajweed ? (night ? Self.tajweedNight : Self.tajweedDay) : (night ? Self.markNight : Self.markDay)
                let frame = mark.frame.insetBy(dx: -Self.markPad, dy: -Self.markPad)
                ZStack(alignment: .topLeading) {
                    Path(roundedRect: frame, cornerRadius: Self.corner)
                        .stroke(color, lineWidth: 2)
                    // and underlined: it differs from the gold highlight in more than its hue
                    Path(CGRect(x: frame.minX + Self.corner / 2, y: frame.maxY - 3, width: max(0, frame.width - Self.corner), height: 3))
                        .fill(color)
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
        .animation(fade, value: placement.marks)
        .allowsHitTesting(false)
    }

    private static let markPad: CGFloat = 2
    private static let corner: CGFloat = 6
    /// My Stream's Android colours: a word not heard, a tajweed remark, and a hidden line's rule, by day and night.
    private static let markDay = Color(red: 0xC2 / 255, green: 0x41 / 255, blue: 0x0C / 255)
    private static let markNight = Color(red: 0xFF / 255, green: 0xB0 / 255, blue: 0x20 / 255)
    private static let tajweedDay = Color(red: 0x0F / 255, green: 0x76 / 255, blue: 0x6E / 255)
    private static let tajweedNight = Color(red: 0x5E / 255, green: 0xEA / 255, blue: 0xD4 / 255)
    private static let ruleDay = Color(red: 0xD9 / 255, green: 0xCB / 255, blue: 0xA6 / 255)
    private static let ruleNight = Color.white.opacity(0.3)
}
