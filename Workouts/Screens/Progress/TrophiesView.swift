// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Progress > Level: what comes next, and every trophy so far.
struct TrophiesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    /// Exercises that were not done for this long are not suggested.
    private static var recentDays: Int { 30 }
    private static var suggested: Int { 3 }

    var body: some View {
        let rewards = app.library.rewards, level = rewards.level, history = app.library.history
        let recent = Set(history.sessions.filter { $0.day.days(until: app.today) <= Self.recentDays }.flatMap { $0.exercises.map(\.exerciseID) })
        let groups = Set(recent.compactMap { app.catalog[$0] }.flatMap(Track.Subject.groups(of:)))
        let subjects = history.recentExerciseIDs.filter(recent.contains).map(Track.Subject.exercise) + Track.Subject.groups.filter(groups.contains)
        let closest = rewards.closest(Self.suggested, among: subjects, units: app.settings.units)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                BackButton { dismiss() }
                Text("Level \(level.number)").type(28, .semibold, em: -0.02, digits: true).padding(.top, 4).accessibilityAddTraits(.isHeader)
                ProgressLine(fraction: level.fraction).padding(.top, 16)
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text("\(level.xp.formatted()) XP").frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(level.left.formatted()) to level \(level.number + 1)").multilineTextAlignment(.trailing)
                }
                .type(13, digits: true).foregroundStyle(Palette.secondary).padding(.top, 10)
                if !closest.isEmpty {
                    SectionLabel(String(localized: "Next")).padding(.top, 28).padding(.bottom, 4)
                    ForEach(closest) { standing in
                        let subject = standing.track.subject
                        link(subject) { StandingRow(standing: standing, title: subject.name(app.catalog) ?? standing.track.goal.title(nil), showsNext: true) }
                    }
                }
                let logged = Set(Track.Subject.groups.filter { !rewards.standings(for: $0, units: app.settings.units).isEmpty })
                if !logged.isDisjoint(with: Track.Subject.regions) { row(String(localized: "Volume per muscle group"), .regions) }
                if !logged.isSubset(of: Track.Subject.regions) { row(String(localized: "Equipment"), .equipment) }
                if !rewards.trophies.isEmpty {
                    SectionLabel(String(localized: "Trophies · \(rewards.trophies.count)")).padding(.top, 28).padding(.bottom, 16)
                    TrophyGrid(trophies: rewards.trophies.reversed()) { trophy, cell in link(trophy.track.subject) { cell } }
                }
                Explanation("A set is \(Rewards.XP.set) XP, a workout \(Rewards.XP.workout), a new best \(Rewards.XP.best), and a trophy \(Rewards.XP.trophy).")
                    .padding(.top, 28)
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    @ViewBuilder private func link(_ subject: Track.Subject, @ViewBuilder _ label: () -> some View) -> some View {
        if let page = ProgressPage(subject) { NavigationLink(value: page, label: label).buttonStyle(.quiet) } else { label() }
    }

    private func row(_ title: String, _ page: ProgressPage) -> some View {
        NavigationLink(value: page) {
            HStack(spacing: 12) {
                Text(title).type(16, .medium).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                RowValue()
            }
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .hairline()
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.quiet)
    }
}

/// Plates side by side, with what each is for.
struct TrophyGrid<Cell: View>: View {
    let trophies: [Trophy]
    /// Wraps a trophy, to make it a link.
    @ViewBuilder var cell: (Trophy, TrophyCell) -> Cell
    @ScaledMetric(relativeTo: .footnote) private var column: CGFloat = 98

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: min(column, 150)), spacing: 12, alignment: .top)], spacing: 22) {
            ForEach(trophies) { cell($0, TrophyCell(trophy: $0)) }
        }
    }
}

struct TrophyCell: View {
    let trophy: Trophy
    @Environment(AppModel.self) private var app

    var body: some View {
        let goal = trophy.track.goal.title(trophy.kind), subject = trophy.track.subject.name(app.catalog)
        let day = Format.dayAndMonth(trophy.day, today: app.today)
        VStack(spacing: 0) {
            TrophyPlate(amount: trophy.amount, goal: trophy.track.goal)
            Text(subject ?? goal).type(13, .medium).lineLimit(2).padding(.top, 10)
            Text(subject == nil ? day : goal).type(12).foregroundStyle(Palette.secondary).padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([subject, goal, Format.amount(trophy.amount, trophy.track.goal), day].compactMap { $0 }.joined(separator: ", ")))
    }
}

/// One goal on the way to its next trophy, behind the last plate that was earned or the one to come.
struct StandingRow: View {
    let standing: Standing
    let title: String
    var showsNext = false

    var body: some View {
        let goal = standing.track.goal, earned = showsNext ? nil : standing.last?.amount
        HStack(spacing: 16) {
            if let amount = earned ?? standing.next { TrophyPlate(amount: amount, goal: goal, isEarned: earned != nil, size: 60) }
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).type(16, .medium)
                    Text(detail).type(13, digits: true).foregroundStyle(Palette.secondary)
                }
                ProgressLine(fraction: standing.fraction)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .hairline()
        .accessibilityElement(children: .combine)
    }

    /// "205 of 225 lb", with the goal in front of it where goals are mixed and the title does not say it.
    private var detail: String {
        let goal = standing.track.goal, now = standing.now
        let text = standing.next.map { String(localized: "\(Format.number(now, goal)) of \(Format.amount($0, goal))") } ?? Format.amount(now, goal)
        let name = goal.title(standing.kind)
        return !showsNext || name == title ? text : "\(name) · \(text)"
    }
}

/// The level, and how far it is to the next.
struct LevelRow<Trailing: View>: View {
    let level: Level
    var isNew = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                (isNew ? Text("You reached level \(level.number)") : Text("Level \(level.number)")).type(16, .medium, digits: true).frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            ProgressLine(fraction: level.fraction)
        }
        .frame(minHeight: Metric.touch)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension Goal {
    func title(_ kind: ExerciseKind?) -> String {
        switch self {
        case .weight: kind == .bodyweight ? String(localized: "Added weight") : String(localized: "Weight")
        case .reps: String(localized: "Reps in a set")
        case .time: String(localized: "Time")
        case .distance: String(localized: "Distance")
        case .volume: String(localized: "Total volume")
        case .totalReps: String(localized: "Total reps")
        case .sets: String(localized: "Sets")
        case .workouts: String(localized: "Workouts")
        case .streak: String(localized: "Day streak")
        }
    }
}

extension Format {
    /// "205", "1,250", "1:30", "3.1".
    static func number(_ amount: Amount, _ goal: Goal) -> String {
        switch goal {
        case .weight: plain((amount.value * 10).rounded(.down) / 10)
        // Rounded down, so it never says the next trophy is there when it is not.
        case .distance: plain((amount.value * 100 + 1e-6).rounded(.down) / 100)
        case .time: clock(Int(amount.value))
        case .volume: grouped((amount.value + 1e-6).rounded(.down))
        case .reps, .totalReps, .sets, .workouts, .streak: grouped(amount.value)
        }
    }

    /// "225 lb", "1,000", "1:30".
    static func amount(_ amount: Amount, _ goal: Goal) -> String {
        let unit = amount.weight?.rawValue ?? amount.distance.map(Format.unit)
        return [number(amount, goal), unit].compactMap { $0 }.joined(separator: " ")
    }

    /// The number on a trophy, and the word under it.
    static func plate(_ amount: Amount, _ goal: Goal) -> (number: String, unit: String) {
        let unit = switch goal {
        case .weight, .volume: amount.weight?.rawValue ?? ""
        case .distance: amount.distance.map(Format.unit) ?? ""
        case .time: String(localized: "min")
        case .reps, .totalReps: String(localized: "reps")
        case .sets: String(localized: "sets")
        case .workouts: amount.value == 1 ? String(localized: "workout") : String(localized: "workouts")
        case .streak: String(localized: "days")
        }
        // "250K" and "2.5M": all of the zeros do not fit.
        if goal == .volume { return (amount.value.formatted(.number.notation(.compactName)), unit) }
        let isWholeMinutes = goal == .time && amount.value >= 60 && amount.value.truncatingRemainder(dividingBy: 60) == 0
        return (isWholeMinutes ? grouped(amount.value / 60) : number(amount, goal), unit)
    }
}
