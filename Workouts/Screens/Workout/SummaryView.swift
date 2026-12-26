// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// What a workout was worth, and what was done in it, once it is saved.
struct SummaryView: View {
    let ending: SessionEngine.Ending
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var isStill
    /// The XP go up and the ring fills from where it was. The trophies come after that.
    @State private var count: Count?
    @State private var isCounted = false
    /// Goes up when a new level is reached, to be felt.
    @State private var levelUps = 0

    /// What the ring shows on its way.
    private struct Count { var xp: Int, number: Int, fraction: Double }

    private var session: LoggedSession { ending.logged }

    var body: some View {
        let bests = app.library.history.bests(in: session), rewards = app.library.rewards
        let xp = rewards.xp(of: session.id), trophies = rewards.trophies(of: session.id)
        let level = rewards.level, before = Level(xp: rewards.xp - xp)
        let isDone = isCounted || isStill
        let shown = isDone ? Count(xp: xp, number: level.number, fraction: level.fraction)
            : count ?? Count(xp: 0, number: before.number, fraction: before.fraction)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Format.longDay(session.day, today: app.today)).type(14, .medium).foregroundStyle(Palette.secondary)
                    Text(session.name).type(30, .semibold, em: -0.02).padding(.top, 2).accessibilityAddTraits(.isHeader)
                    reward(shown, isDone: isDone, isNew: before.number < level.number, xp: xp, level: level).padding(.top, 24)
                    HStack(alignment: .top, spacing: 0) {
                        Stat(value: Format.clock(Int(session.duration)), label: String(localized: "time"), alignment: .center)
                        Stat(value: session.setCount.formatted(), label: session.setCount == 1 ? String(localized: "set") : String(localized: "sets"), alignment: .center)
                        Stat(value: Format.volume(Volume.kg(session.weighed(app.library.bodyWeights)), app.settings.units.weight),
                             label: String(localized: "\(app.settings.units.weight.rawValue) lifted"), alignment: .center)
                    }
                    .padding(.top, 26)
                    if !trophies.isEmpty {
                        heading(String(localized: "New trophies"), xp: trophies.count * Rewards.XP.trophy).padding(.bottom, 14)
                        TrophyGrid(trophies: trophies, isLarge: true) { _, cell in cell }.padding(.bottom, 8)
                            .scaleEffect(isDone ? 1 : 0.85)
                            .opacity(isDone ? 1 : 0)
                    }
                    if session.day.week() == app.today.week() {
                        heading(String(localized: "This week's goals"), xp: rewards.goals.count { $0.session == session.id } * Rewards.XP.goal).padding(.bottom, 14)
                        WeekGoalRings(goals: rewards.goals)
                    }
                    if !bests.isEmpty {
                        heading(String(localized: "New bests"), xp: bests.count * Rewards.XP.best).padding(.bottom, 4)
                        ForEach(bests, id: \.exerciseID) { best in
                            HStack(spacing: 16) {
                                Text(app.catalog[best.exerciseID]?.name ?? best.exerciseID).type(15)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(Format.headline(best.headline)).type(15, .semibold, digits: true).foregroundStyle(Palette.accent)
                            }
                            .padding(.vertical, 8).frame(minHeight: 48).hairline()
                            .accessibilityElement(children: .combine)
                        }
                    }
                    BodyMap(exercises: session.exercises.compactMap { app.catalog[$0.exerciseID] }, height: BodyMap.summary).padding(.top, 30)
                    if !session.heart.isEmpty {
                        SectionLabel(String(localized: "Heart rate")).padding(.top, 24).padding(.bottom, 12)
                        HeartRateView(session: session).padding(.bottom, 8)
                    }
                    if let workout = app.library.workout(session.workoutID), ending.listBefore != nil {
                        Toggle(isOn: Binding { app.keepsChanges } set: { app.keepsChanges = $0 }) {
                            Text("Save these changes to \(workout.name)").type(15)
                        }
                        .toggleStyle(PlainSwitch())
                        .padding(.vertical, 8).frame(minHeight: 56).hairline()
                    }
                    if let note = app.healthNote {
                        HStack(spacing: 8) {
                            Icon("heart", size: 16).frame(width: 18)
                            Text(note).type(14)
                        }
                        .foregroundStyle(Palette.secondary).padding(.top, 16)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, Metric.margin)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            Button("Done") { app.closeSummary() }.buttonStyle(.wide).padding(.horizontal, Metric.margin).padding(.bottom, 8)
        }
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .haptic(.success, on: levelUps)
        .task { await play(from: before, to: level, xp: xp) }
    }

    private func heading(_ title: String, xp: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            SectionLabel(title)
            if xp > 0 { XPLabel(xp: xp) }
        }
        .padding(.top, 30)
        .accessibilityElement(children: .combine)
    }

    /// The level in its ring, and what this workout added to it.
    private func reward(_ shown: Count, isDone: Bool, isNew: Bool, xp: Int, level: Level) -> some View {
        let streak = app.library.dayLog.currentStreak()
        return VStack(spacing: 0) {
            ProgressRing(fraction: shown.fraction, width: 9)
                .overlay {
                    VStack(spacing: 0) {
                        Text("Level").type(14, .medium).foregroundStyle(Palette.secondary)
                        Text(shown.number.formatted()).type(56, .semibold, em: -0.03, digits: true).contentTransition(.numericText(value: Double(shown.number)))
                    }
                    .lineLimit(1).minimumScaleFactor(0.5).padding(20)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                .frame(width: 156, height: 156)
            Text("+\(shown.xp.formatted()) XP").type(28, .semibold, em: -0.02, digits: true).foregroundStyle(Palette.accent)
                .contentTransition(.numericText(value: Double(shown.xp)))
                .padding(.top, 14)
            Group {
                if isNew { Text("You reached level \(level.number)") } else { Text("\(level.left.formatted()) XP to level \(level.number + 1)") }
            }
            .type(15, isNew ? .semibold : .regular, digits: true).foregroundStyle(isNew ? Palette.primary : Palette.secondary).padding(.top, 2)
            // Not while the ring is still on its way there.
            .opacity(isDone ? 1 : 0)
            if streak > 1 {
                HStack(spacing: 6) {
                    Icon("flame", size: 16).foregroundStyle(Palette.accent)
                    Text("\(streak)-day streak").type(15, .medium, digits: true)
                }
                .padding(.top, 12)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Level \(level.number)"))
        .accessibilityValue(Text("+\(xp.formatted()) XP"))
    }

    /// Fills the ring, and starts it over at a new level.
    private func play(from before: Level, to level: Level, xp: Int) async {
        guard !isStill, !isCounted else { return }
        do {
            count = Count(xp: 0, number: before.number, fraction: before.fraction)
            try await Task.sleep(for: .seconds(0.45))
            // A strong first workout can be several levels, which nobody wants to wait for.
            if before.number < level.number {
                withAnimation(.easeIn(duration: 0.7)) { count = Count(xp: xp, number: before.number, fraction: 1) }
                try await Task.sleep(for: .seconds(0.75))
                count = Count(xp: xp, number: before.number, fraction: 0)
                levelUps += 1
            }
            withAnimation(.snappy(duration: 0.9)) { isCounted = true }
        } catch {}
    }
}

/// A big number over a small word.
struct Stat: View {
    let value: String
    let label: String
    /// A second line under the word.
    var note: String?
    var size: CGFloat = 26
    var alignment: HorizontalAlignment = .leading
    var color = Palette.primary

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            // A number that has to shrink stays on the line of the ones next to it.
            Text(verbatim: "0").type(size, .semibold, em: -0.02, digits: true).hidden()
                .frame(maxWidth: .infinity)
                .overlay(alignment: Alignment(horizontal: alignment, vertical: .firstTextBaseline)) {
                    Text(value).type(size, .semibold, em: -0.02, digits: true).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
                }
            Text(label).type(13).foregroundStyle(Palette.secondary)
            if let note { Text(note).type(13, digits: true).foregroundStyle(Palette.secondary) }
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .top))
        .accessibilityElement(children: .combine)
    }
}
