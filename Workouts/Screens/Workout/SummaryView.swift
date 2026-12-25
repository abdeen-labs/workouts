// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// What was just done, once it is saved.
struct SummaryView: View {
    let ending: SessionEngine.Ending
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var isStill
    /// The line starts where the level was before this workout.
    @State private var isCounted = false

    private var session: LoggedSession { ending.logged }

    var body: some View {
        let bests = app.library.history.bests(in: session), rewards = app.library.rewards
        let xp = rewards.xp(of: session.id), trophies = rewards.trophies(of: session.id)
        let level = rewards.level, isNew = Level(xp: rewards.xp - xp).number < level.number
        let before = Level(xp: max(rewards.xp - xp, Level.start(of: level.number)))
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Format.longDay(session.day, today: app.today)).type(14, .medium).foregroundStyle(Palette.secondary)
                    Text(session.name).type(30, .semibold, em: -0.02).padding(.top, 2).accessibilityAddTraits(.isHeader)
                    HStack(alignment: .top, spacing: 0) {
                        Stat(value: Format.clock(Int(session.duration)), label: String(localized: "time"))
                        Stat(value: session.setCount.formatted(), label: session.setCount == 1 ? String(localized: "set") : String(localized: "sets"))
                        Stat(value: Format.volume(Volume.kg(session.weighed(app.library.bodyWeights)), app.settings.units.weight),
                             label: String(localized: "\(app.settings.units.weight.rawValue) lifted"))
                    }
                    .padding(.top, 26)
                    LevelRow(level: isCounted || isStill ? level : before, isNew: isNew) {
                        Text("+\(xp.formatted()) XP").type(16, .semibold, digits: true).foregroundStyle(Palette.accent)
                    }
                    .padding(.top, 18)
                    BodyMap(exercises: session.exercises.compactMap { app.catalog[$0.exerciseID] }, height: BodyMap.summary).padding(.top, 22)
                    if !trophies.isEmpty {
                        SectionLabel(String(localized: "New trophies")).padding(.top, 20).padding(.bottom, 14)
                        TrophyGrid(trophies: trophies, isLarge: true) { _, cell in cell }.padding(.bottom, 8)
                    }
                    if !bests.isEmpty {
                        SectionLabel(String(localized: "New bests")).padding(.top, 20).padding(.bottom, 4)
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
        .onAppear { withAnimation(.easeOut(duration: 0.9).delay(0.35)) { isCounted = true } }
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
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .top))
        .accessibilityElement(children: .combine)
    }
}
