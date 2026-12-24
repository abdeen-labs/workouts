// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct WorkoutsWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        WeekWidget()
        WorkoutLiveActivity()
    }
}

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutAttributes.self) { context in
            // The system cuts the card off at 160 points, so it is tighter than the mockup.
            VStack(spacing: 0) {
                Heading(state: context.state)
                Details(context: context).padding(.top, 2)
            }
            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 12)
            .foregroundStyle(Palette.primary)
            .activityBackgroundTint(Palette.sheet)
            .activitySystemActionForegroundColor(Palette.primary)
            .environment(\.colorScheme, .dark)
        } dynamicIsland: { context in
            DynamicIsland {
                // The island has a fixed height, so the time and the set sit beside the camera.
                DynamicIslandExpandedRegion(.leading) {
                    RunningTime(context: context).font(.system(size: 28, weight: .semibold).monospacedDigit()).tracking(-0.5)
                        .foregroundStyle(Palette.primary).lineLimit(1).minimumScaleFactor(0.6).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.position).font(.system(size: 14).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(Palette.secondary).padding(.trailing, 6).frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(context.state.exercise).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            LastTime(state: context.state)
                        }
                        TimerBar(context: context).padding(.top, 8)
                        Buttons(state: context.state, height: 42).padding(.top, 10)
                    }
                    .padding(.horizontal, 6).foregroundStyle(Palette.primary)
                }
            } compactLeading: {
                Dot().padding(.leading, 4)
            } compactTrailing: {
                RunningTime(context: context).font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing).frame(maxWidth: 46, alignment: .trailing)
            } minimal: {
                Dot()
            }
            .keylineTint(Palette.accent)
        }
    }
}

private struct Dot: View {
    var body: some View { Circle().fill(Palette.accent).frame(width: 10, height: 10).accessibilityLabel(Text("Active workout")) }
}

private struct Heading: View {
    let state: WorkoutAttributes.ContentState
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(state.exercise).font(.system(size: 16, weight: .semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(state.position).font(.system(size: 14).monospacedDigit()).foregroundStyle(Palette.secondary)
        }
    }
}

/// The Lock Screen's timer, bar and buttons.
private struct Details: View {
    let context: ActivityViewContext<WorkoutAttributes>

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // A running time takes all the width it is offered, so a hidden one of the right length sets its size.
                Text(verbatim: widest).hidden().accessibilityHidden(true)
                    .overlay(alignment: .leadingFirstTextBaseline) { RunningTime(context: context).minimumScaleFactor(0.6) }
                    .font(.system(size: 32, weight: .semibold).monospacedDigit()).tracking(-0.64).lineLimit(1)
                Text(title).textCase(.uppercase).font(.system(size: 12, weight: .semibold)).tracking(0.96)
                    .foregroundStyle(Palette.secondary).lineLimit(1)
                Spacer(minLength: 4)
                LastTime(state: context.state)
            }
            TimerBar(context: context).padding(.top, 6)
            Buttons(state: context.state, height: 44).padding(.top, 10)
        }
    }

    private var widest: String {
        switch context.state.timer {
        case .rest(let start, let end): context.isOver ? "+00:00" : end.timeIntervalSince(start) < 600 ? "0:00" : "00:00"
        case .paused(let remaining, _): remaining < 600 ? "0:00" : "00:00"
        case .clock(let start): start.timeIntervalSinceNow > -600 ? "00:00" : "0:00:00"
        case .workout: "0:00:00"
        }
    }

    private var title: LocalizedStringKey {
        switch context.state.timer {
        case .rest: context.isOver ? "Rest over" : "Rest"
        case .paused: "Paused"
        case .clock, .workout: "Time"
        }
    }
}

private struct LastTime: View {
    let state: WorkoutAttributes.ContentState
    var body: some View {
        if let last = state.lastTime {
            Text("Last time \(last)").font(.system(size: 14).monospacedDigit()).foregroundStyle(Palette.secondary).lineLimit(1)
        }
    }
}

private struct Buttons: View {
    let state: WorkoutAttributes.ContentState
    let height: CGFloat

    var body: some View {
        if state.loggable != nil || isResting {
            HStack(spacing: 10) {
                if let set = state.loggable {
                    Button(intent: LogSetIntent(row: set.row)) { label("Log \(set.values)", Palette.background, on: Palette.primary) }
                }
                if isResting {
                    Button(intent: SkipRestIntent()) { label("Skip rest", Palette.primary, on: Palette.key) }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var isResting: Bool {
        switch state.timer {
        case .rest, .paused: true
        case .clock, .workout: false
        }
    }

    private func label(_ text: LocalizedStringKey, _ color: Color, on background: Color) -> some View {
        Text(text).font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(color).lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(background, in: .rect(cornerRadius: 14, style: .continuous))
    }
}

private struct TimerBar: View {
    let context: ActivityViewContext<WorkoutAttributes>

    var body: some View {
        switch context.state.timer {
        case .rest(let start, let end):
            Group {
                if context.isOver {
                    Capsule().fill(Palette.accent)
                } else {
                    ProgressView(timerInterval: start...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.linear).tint(Palette.primary)
                }
            }
            .frame(height: 4)
        case .paused(_, let fraction):
            ProgressView(value: fraction).progressViewStyle(.linear).tint(Palette.placeholder).frame(height: 4)
        case .clock, .workout: EmptyView()
        }
    }
}

/// Counts by itself: the system redraws it, no update is sent.
private struct RunningTime: View {
    let context: ActivityViewContext<WorkoutAttributes>

    var body: some View {
        switch context.state.timer {
        case .rest(let start, let end):
            if context.isOver {
                Text("+\(Text(timerInterval: end...end.addingTimeInterval(3600 * 8), countsDown: false))").foregroundStyle(Palette.accent)
            } else {
                Text(timerInterval: start...end, countsDown: true)
            }
        case .paused(let remaining, _):
            Text(Duration.seconds(remaining), format: .time(pattern: .minuteSecond)).foregroundStyle(Palette.secondary)
        case .clock(let start):
            Text(timerInterval: start...start.addingTimeInterval(3600 * 8), countsDown: false).foregroundStyle(Palette.accent)
        case .workout:
            Text(timerInterval: context.attributes.startedAt...context.attributes.startedAt.addingTimeInterval(3600 * 8), countsDown: false)
        }
    }
}

private extension ActivityViewContext<WorkoutAttributes> {
    /// The rest's end is also the activity's stale date, so the system draws this again at the right moment.
    var isOver: Bool {
        guard case .rest(_, let end) = state.timer else { return false }
        return isStale || end <= .now
    }
}
