// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Progress > Level: what comes next, and the trophies as good as they have got.
struct TrophiesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    /// Lifts that were not done for this long are not suggested.
    private static var recentDays: Int { 30 }
    private static var suggested: Int { 3 }

    var body: some View {
        let rewards = app.library.rewards, level = rewards.level, history = app.library.history
        let recent = Set(history.sessions.filter { $0.day.days(until: app.today) <= Self.recentDays }.flatMap { $0.exercises.map(\.exerciseID) })
        let done = history.recentExerciseIDs.filter(recent.contains).compactMap { app.catalog[$0] }
        let groups = Set(done.flatMap(Track.Subject.groups(of:)))
        let lifts = done.compactMap(Lift.init).reduce(into: [Lift]()) { if !$0.contains($1) { $0.append($1) } }
        let subjects = lifts.map(Track.Subject.lift) + Track.Subject.groups.filter(groups.contains)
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
                    ForEach(closest) { StandingRow(standing: $0, title: $0.track.subject.name ?? $0.track.title, showsNext: true) }
                }
                if Lift.allCases.contains(where: { !rewards.standings(for: .lift($0), units: app.settings.units).isEmpty }) {
                    row(String(localized: "Exercises"), .lifts)
                }
                let logged = Set(Track.Subject.groups.filter { !rewards.standings(for: $0, units: app.settings.units).isEmpty })
                if !logged.isDisjoint(with: Track.Subject.regions) { row(String(localized: "Volume per muscle group"), .regions) }
                if !logged.isSubset(of: Track.Subject.regions) { row(String(localized: "Equipment"), .equipment) }
                let trophies = rewards.collection
                if !trophies.isEmpty {
                    SectionLabel(String(localized: "Trophies · \(trophies.count)")).padding(.top, 28).padding(.bottom, 14)
                    TrophyGrid(trophies: trophies) { trophy, cell in
                        NavigationLink(value: ProgressPage.trophy(trophy.track)) { cell }.buttonStyle(.quiet)
                    }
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

/// Trophies side by side, with what each is for.
struct TrophyGrid<Cell: View>: View {
    let trophies: [Trophy]
    /// For a few that are new.
    var isLarge = false
    /// Wraps a trophy, to make it a link.
    @ViewBuilder var cell: (Trophy, TrophyCell) -> Cell
    @ScaledMetric(relativeTo: .footnote) private var column: CGFloat = 98

    var body: some View {
        let isAlone = isLarge && trophies.count == 1
        let item = isAlone ? GridItem.Size.flexible() : .adaptive(minimum: min(isLarge ? column * 1.5 : column, 150))
        LazyVGrid(columns: [GridItem(item, spacing: 12, alignment: .top)], spacing: 24) {
            ForEach(trophies) { cell($0, TrophyCell(trophy: $0, size: isLarge ? 220 : 160, isAlone: isAlone)) }
        }
    }
}

struct TrophyCell: View {
    let trophy: Trophy
    /// Less where the column is narrower.
    var size: CGFloat = 160
    /// With no others next to it to line up with.
    var isAlone = false
    @Environment(AppModel.self) private var app

    var body: some View {
        let goal = trophy.track.title, subject = trophy.track.subject.name
        let day = Format.dayAndMonth(trophy.day, today: app.today)
        VStack(spacing: 0) {
            TrophyArt(statue: trophy.track.statue, material: trophy.material, isTrimmed: isAlone, size: size)
            Text(subject ?? goal).type(13, .medium).lineLimit(2).padding(.top, 8)
            Text(Format.trophy(trophy.amount, trophy.track.goal)).type(12, digits: true).foregroundStyle(Palette.secondary).padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([subject, goal, trophy.material.name, Format.amount(trophy.amount, trophy.track.goal), day].compactMap { $0 }.joined(separator: ", ")))
    }
}

/// One goal on the way to its next trophy, behind the last one that was earned or the one to come. Opens all of them.
struct StandingRow: View {
    let standing: Standing
    let title: String
    var showsNext = false

    var body: some View {
        NavigationLink(value: ProgressPage.trophy(standing.track)) { label }.buttonStyle(.quiet)
    }

    private var label: some View {
        let earned = showsNext ? nil : standing.last
        return StandingLabel(statue: standing.track.statue, material: earned?.material ?? standing.material, isEarned: earned != nil,
                             title: title, detail: detail, fraction: standing.fraction)
            .hairline()
    }

    /// With the goal in front of it where goals are mixed and the title does not say it.
    private var detail: String {
        let text = standing.next.map(standing.progress(to:)) ?? Format.amount(standing.now, standing.track.goal)
        let name = standing.track.title
        return !showsNext || name == title ? text : "\(name) · \(text)"
    }
}

/// A trophy, and how far along it is.
struct StandingLabel: View {
    let statue: Statue
    let material: TrophyMaterial
    let isEarned: Bool
    let title: String
    let detail: String
    let fraction: Double

    var body: some View {
        HStack(spacing: 16) {
            TrophyArt(statue: statue, material: material, isEarned: isEarned, isTrimmed: true, size: 76).frame(height: 76)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).type(16, .medium)
                    Text(detail).type(13, digits: true).foregroundStyle(Palette.secondary)
                }
                ProgressLine(fraction: fraction)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

extension Standing {
    /// "205 of 225 lb".
    func progress(to amount: Amount) -> String {
        String(localized: "\(Format.number(now, track.goal)) of \(Format.amount(amount, track.goal))")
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

extension TrophyMaterial {
    var name: String {
        switch self {
        case .copper: String(localized: "Copper")
        case .iron: String(localized: "Iron")
        case .bronze: String(localized: "Bronze")
        case .silver: String(localized: "Silver")
        case .gold: String(localized: "Gold")
        case .diamond: String(localized: "Diamond")
        case .emerald: String(localized: "Emerald")
        case .ruby: String(localized: "Ruby")
        case .amethyst: String(localized: "Amethyst")
        case .opal: String(localized: "Opal")
        }
    }
}

extension Track {
    /// What it counts.
    var title: String {
        switch goal {
        case .weight: if case .lift(let lift) = subject, lift.addsWeight { String(localized: "Added weight") } else { String(localized: "Weight") }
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
        // Rounded down, so it never says the next trophy is there when it is not. A weight is kept in kilograms, and 300 lb comes back a hair short.
        case .weight: plain((amount.value * 10 + 1e-6).rounded(.down) / 10)
        case .distance: ((amount.value * 100 + 1e-6).rounded(.down) / 100).formatted(.number.precision(.fractionLength(0...2)))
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

    /// What a trophy is for, with its unit and short enough to go under it: "225 lb", "250K lb", "30 min", "1,000 reps".
    static func trophy(_ amount: Amount, _ goal: Goal) -> String {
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
        if goal == .volume { return "\(amount.value.formatted(.number.notation(.compactName))) \(unit)" }
        let isWholeMinutes = goal == .time && amount.value >= 60 && amount.value.truncatingRemainder(dividingBy: 60) == 0
        return "\(isWholeMinutes ? grouped(amount.value / 60) : number(amount, goal)) \(unit)"
    }
}
