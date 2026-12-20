// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The rest timer. Its three buttons keep their places in every state: Restart, then Start, Pause or Resume, then Skip.
struct RestBar: View {
    let engine: SessionEngine
    @Binding var isAdjusting: Bool

    var body: some View {
        TimelineView(.periodic(from: engine.rest.startedAt ?? .distantPast, by: 1)) { _ in
            let now = engine.library.now()
            content(engine.rest, engine.rest.phase(at: now), now)
        }
    }

    private func content(_ rest: RestTimer, _ phase: RestTimer.Phase, _ now: Date) -> some View {
        VStack(spacing: 12) {
            HStack(alignment: .bottom) {
                Button { withAnimation(.snappy(duration: 0.2)) { isAdjusting.toggle() } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(phase)).textCase(.uppercase).type(12, .semibold, em: 0.08).foregroundStyle(Palette.secondary).lineLimit(1)
                        Text(time(rest, phase, now)).type(34, .semibold, em: -0.02, digits: true)
                            .foregroundStyle(isAdjusting ? Palette.primary : phase == .idle ? Palette.placeholder : phase == .over ? Palette.accent : phase == .paused ? Palette.secondary : Palette.primary)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(minHeight: 48, alignment: .bottomLeading)
                }
                .buttonStyle(.quiet(.press))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Rest"))
                .accessibilityValue(Text(time(rest, phase, now)))
                .accessibilityHint(Text("Adjust rest duration"))
                .accessibilityAddTraits(.isButton)
                Spacer(minLength: 12)
                if isAdjusting { adjusting } else { controls(phase) }
            }
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.upcoming)
                    Capsule().fill(phase == .over ? Palette.accent : phase == .paused ? Palette.placeholder : Palette.primary)
                        .frame(width: box.size.width * (isAdjusting || phase == .idle ? 0 : phase == .over ? 1 : rest.fraction(at: now)))
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
        }
    }

    private func title(_ phase: RestTimer.Phase) -> LocalizedStringKey {
        if isAdjusting {
            // The rest can outlast a swipe to the next exercise, and the length belongs to the one it started on.
            let owner = engine.restExercise
            return owner.id == engine.current.id ? "Rest for this exercise" : "Rest for \(engine.info(owner)?.name ?? "")"
        }
        return switch phase { case .idle, .running: "Rest"; case .paused: "Paused"; case .over: "Rest over" }
    }

    private func time(_ rest: RestTimer, _ phase: RestTimer.Phase, _ now: Date) -> String {
        if isAdjusting { return Format.clock(rest.length) }
        return switch phase {
        case .idle: Format.clock(rest.length)
        case .running, .paused: Format.clock(rest.remaining(at: now))
        case .over: "+" + Format.clock(rest.overtime(at: now))
        }
    }

    @ViewBuilder private func controls(_ phase: RestTimer.Phase) -> some View {
        HStack(spacing: 8) {
            if phase == .idle {
                gap
                round("play", "Start rest") { engine.startRest() }
                gap
            } else {
                round("arrow.counterclockwise", "Restart") { engine.restartRest() }
                switch phase {
                case .running: round("pause", "Pause") { engine.pauseRest() }
                case .paused: round("play", "Resume", isFilled: true) { engine.resumeRest() }
                default: gap
                }
                if phase == .over {
                    round("xmark", "Dismiss") { engine.clearRest() }
                } else {
                    round("forward.end", "Skip rest") { engine.clearRest() }
                }
            }
        }
    }

    private var adjusting: some View {
        HStack(spacing: 8) {
            text("−15") { engine.adjustRest(by: -RestTimer.step) }.accessibilityLabel(Text("15 seconds less"))
            text("+15") { engine.adjustRest(by: RestTimer.step) }.accessibilityLabel(Text("15 seconds more"))
            round("checkmark", "Done", isFilled: true) { withAnimation(.snappy(duration: 0.2)) { isAdjusting = false } }
        }
    }

    private var gap: some View { Color.clear.frame(width: 48, height: 48).accessibilityHidden(true) }

    private func text(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: label).type(15, .semibold, digits: true).lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 48, height: 48)
                .background(Palette.control, in: .circle)
        }
        .buttonStyle(.quiet(.press))
    }

    /// Symbols fill their box differently, so each is sized to look the same.
    private static let sizes: [String: CGFloat] = ["arrow.counterclockwise": 19, "pause": 14, "play": 15, "forward.end": 15, "xmark": 13, "checkmark": 15]

    private func round(_ icon: String, _ label: LocalizedStringKey, isFilled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Icon(icon, size: Self.sizes[icon] ?? 16).foregroundStyle(isFilled ? Palette.background : Palette.primary)
                .frame(width: 48, height: 48)
                .background(isFilled ? Palette.primary : Palette.control, in: .circle)
        }
        .buttonStyle(.quiet(.press))
        .accessibilityLabel(Text(label))
    }
}
