// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

// MARK: During a workout

/// The heart rate right now. The heart is an empty outline for as long as no monitor has anything to say.
struct Pulse: View {
    let engine: SessionEngine
    let now: Date

    var body: some View {
        if engine.measuresHeart {
            let bpm = engine.pulse.flatMap { $0.isCurrent(at: now) ? $0.bpm : nil }
            HStack(spacing: 7) {
                BeatingHeart(engine: engine, isBeating: bpm != nil)
                if let bpm {
                    Text(bpm.formatted()).type(17, .semibold, digits: true)
                        .contentTransition(.numericText(value: Double(bpm)))
                        .transition(.opacity.combined(with: .offset(x: -6)))
                }
            }
            .animation(.snappy(duration: 0.35), value: bpm)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Heart rate"))
            .accessibilityValue(bpm.map { Text("\($0) beats per minute") } ?? Text("No reading"))
        }
    }
}

/// Beats as fast as the user's own: twice in a row, as hearts do, with an echo that spreads and fades.
private struct BeatingHeart: View {
    let engine: SessionEngine
    let isBeating: Bool
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 15
    @State private var beat = 0

    private struct Echo { var scale = 1.0, opacity = 0.0 }

    var body: some View {
        let length = length
        ZStack {
            if isBeating {
                Icon("heart.fill", size: size)
                    .keyframeAnimator(initialValue: Echo(), trigger: beat) { heart, echo in
                        heart.scaleEffect(echo.scale).opacity(echo.opacity)
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) {
                            MoveKeyframe(1)
                            CubicKeyframe(2.1, duration: length * 0.75)
                        }
                        KeyframeTrack(\.opacity) {
                            MoveKeyframe(0.45)
                            CubicKeyframe(0, duration: length * 0.75)
                        }
                    }
                Icon("heart.fill", size: size)
                    .keyframeAnimator(initialValue: 1.0, trigger: beat) { $0.scaleEffect($1) } keyframes: { _ in
                        CubicKeyframe(1.26, duration: length * 0.13)
                        CubicKeyframe(1, duration: length * 0.13)
                        CubicKeyframe(1.13, duration: length * 0.12)
                        CubicKeyframe(1, duration: length * 0.27)
                    }
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                Icon("heart", size: size).foregroundStyle(Palette.placeholder).transition(.opacity)
            }
        }
        .foregroundStyle(Palette.accent)
        // One beat at a time, so a new pace takes over from the next beat without a jump.
        .task(id: isBeating && phase == .active && !isStill) {
            guard isBeating, phase == .active, !isStill else { return }
            while !Task.isCancelled {
                beat += 1
                try? await Task.sleep(for: .seconds(self.length))
            }
        }
    }

    /// Seconds from one beat to the next.
    private var length: Double { 60 / Double(engine.pulse?.bpm ?? 60) }
}

// MARK: Afterward

/// The heart rate through one past workout. Each bar goes from the lowest to the highest in its part of it, and the one with the peak is
/// orange. A finger on them tells the time and the exercise.
struct HeartRateView: View {
    let session: LoggedSession
    var size: CGFloat = 22
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var isStill
    /// From 0 to 1, each once it is on screen: the numbers can be there before the bars, and must not wait at a wrong value.
    @State private var counted = 0.0
    @State private var drawn = 0.0
    @State private var width: CGFloat = 0
    @State private var picked: Int?

    private static let height: CGFloat = 104
    private static let bar: CGFloat = 4
    private static let gap: CGFloat = 3

    var body: some View {
        if let average = session.heart.average, let highest = session.heart.highest, let lowest = session.heart.lowest {
            let bars = session.heart.bars(Int((width + Self.gap) / (Self.bar + Self.gap)), over: session.duration)
            VStack(alignment: .leading, spacing: 18) {
                ZStack(alignment: .topLeading) {
                    HStack(alignment: .top, spacing: 10) {
                        CountUp(from: lowest, to: average, label: String(localized: "average"), size: size, progress: counted)
                        CountUp(from: lowest, to: highest, label: String(localized: "highest"), size: size, color: Palette.accent, progress: counted)
                        CountUp(from: lowest, to: lowest, label: String(localized: "lowest"), size: size, progress: counted)
                    }
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .opacity(picked == nil ? 1 : 0)
                    .onScrollVisibilityChange(threshold: 0.3) { if $0 { play($counted) } }
                    if let picked, let range = bars.ranges[picked] { moment(range, at: bars.time(of: picked)).transition(.opacity) }
                }
                .animation(.easeOut(duration: 0.15), value: picked == nil)
                VStack(spacing: 8) {
                    chart(bars, highest: highest, lowest: lowest)
                    HStack {
                        Text(Format.clock(0))
                        Spacer()
                        // The bars end on a whole step, a moment after the workout.
                        Text(Format.clock(Int(session.duration > 0 ? session.duration : bars.seconds)))
                    }
                    .type(11, digits: true).foregroundStyle(Palette.secondary)
                }
            }
            .haptic(on: picked) { $1 == nil ? nil : .pick }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Heart rate"))
            .accessibilityValue(Text("Average \(average), highest \(highest), lowest \(lowest) beats per minute"))
        }
    }

    /// What the finger is on.
    private func moment(_ range: ClosedRange<Int>, at seconds: Double) -> some View {
        let bpm = range.count == 1 ? range.lowerBound.formatted() : "\(range.lowerBound)–\(range.upperBound)"
        let exercise = session.exercise(at: seconds).flatMap { app.catalog[$0.exerciseID]?.name }
        return HStack(alignment: .top, spacing: 10) {
            Stat(value: bpm, label: String(localized: "bpm"), size: size)
            Stat(value: Format.clock(Int(seconds)), label: exercise ?? String(localized: "time"), size: size).containerRelativeFrame(.horizontal) { width, _ in width * 0.52 }
        }
        .lineLimit(1)
    }

    private func chart(_ bars: HeartRate.Bars, highest: Int, lowest: Int) -> some View {
        // A steady heart is a row of dots in the middle, not a mountain range.
        let middle = Double(lowest + highest) / 2, half = max(Double(highest - lowest) / 2, 15)
        let peak = bars.ranges.firstIndex { $0?.upperBound == highest }
        func shape(_ isShown: (Int) -> Bool) -> RangeBars {
            RangeBars(ranges: bars.ranges.enumerated().map { isShown($0) ? $1 : nil }, scale: (middle - half)...(middle + half), width: Self.bar, progress: drawn)
        }
        return ZStack {
            VStack(spacing: 0) {
                ForEach(0..<3) { line in
                    if line > 0 { Spacer(minLength: 0) }
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                }
            }
            shape { $0 != peak && $0 != picked }.fill(picked == nil ? Palette.primary : Palette.placeholder)
            shape { $0 == peak }.fill(Palette.accent)
            shape { $0 == picked && $0 != peak }.fill(Palette.primary)
        }
        .animation(.easeOut(duration: 0.15), value: picked == nil)
        .frame(height: Self.height)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(.rect)
        .gesture(HorizontalPan(follow: { picked = bars.nearest(to: $0 / max(1, width)) }) { phase in
            if case .changed = phase { return }
            picked = nil
        })
        .onScrollVisibilityChange(threshold: 0.4) { if $0 { play($drawn) } }
    }

    private func play(_ progress: Binding<Double>) {
        guard progress.wrappedValue == 0 else { return }
        if isStill { progress.wrappedValue = 1 } else { withAnimation(.linear(duration: 1.3).delay(0.1)) { progress.wrappedValue = 1 } }
    }
}

/// Upright bars that grow out of their middle, one after another from the left, and swing past their size a little.
private struct RangeBars: Shape {
    let ranges: [ClosedRange<Int>?]
    let scale: ClosedRange<Double>
    let width: CGFloat
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// How much of the time one bar takes.
    private static let share = 0.35

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // A round end stays inside.
        let height = rect.height - width, span = scale.upperBound - scale.lowerBound
        func y(_ bpm: Int) -> CGFloat { rect.maxY - width / 2 - height * (Double(bpm) - scale.lowerBound) / span }
        for (i, range) in ranges.enumerated() {
            guard let range else { continue }
            let begin = Double(i) / Double(ranges.count) * (1 - Self.share), part = min(1, (progress - begin) / Self.share)
            guard part > 0 else { continue }
            let left = part - 1, grown = 1 + 2.4 * left * left * left + 1.4 * left * left
            let top = y(range.upperBound), bottom = y(range.lowerBound), length = (bottom - top + width) * grown
            let x = rect.minX + rect.width * (Double(i) + 0.5) / Double(ranges.count)
            // It begins as a dot, not as a dash.
            let width = min(width, length)
            path.addRoundedRect(in: CGRect(x: x - width / 2, y: (top + bottom - length) / 2, width: width, height: length),
                                cornerSize: CGSize(width: width / 2, height: width / 2))
        }
        return path
    }
}

/// A number that runs up along with the bars.
private struct CountUp: View, Animatable {
    let from: Int
    let to: Int
    let label: String
    let size: CGFloat
    var color = Palette.primary
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let left = 1 - progress
        Stat(value: Int((Double(from) + Double(to - from) * (1 - left * left * left)).rounded()).formatted(), label: label, size: size, color: color)
    }
}
