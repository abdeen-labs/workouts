// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// Something to get done before the week is over. It asks for a usual week, never for more than the one before: whoever keeps going gets it,
/// and nobody has to skip their rest days for it.
struct WeekGoal: Sendable, Equatable, Identifiable {
    enum Kind: Sendable, CaseIterable { case days, sets, muscles }

    var kind: Kind
    var target: Int
    var count = 0
    /// The workout that got there.
    var session: UUID?

    var id: Kind { kind }
    var isReached: Bool { count >= target }
    var fraction: Double { min(1, Double(count) / Double(target)) }
}

/// One calendar week of training, and its goals.
struct TrainingWeek: Sendable, Equatable {
    let first: DayKey
    private let end: DayKey
    private(set) var goals: [WeekGoal]
    private var days: Set<DayKey> = []
    private var regions: Set<BodyRegion> = []

    /// How many weeks back a usual week is looked for.
    private static let memory = 4

    /// - Parameters:
    ///   - day: The first day in it that something was done, or today when nothing was.
    ///   - earlier: The weeks with a workout before it, oldest first.
    init(of day: DayKey, after earlier: [TrainingWeek], calendar: Calendar) {
        let first = day.week(calendar: calendar)[0], oldest = first.adding(-7 * Self.memory, calendar: calendar)
        self.first = first
        end = first.adding(7, calendar: calendar)
        let recent = earlier.suffix(Self.memory).filter { $0.first >= oldest }
        /// Of the weeks with a workout, so that a week off does not count.
        func usual(_ kind: WeekGoal.Kind) -> Int {
            let counts = recent.compactMap { week in week.goals.first { $0.kind == kind }?.count }.sorted()
            return counts.isEmpty ? 0 : counts[(counts.count - 1) / 2]
        }
        if recent.isEmpty {
            // Who starts on a Friday has two days. Which muscles they train is not known yet.
            let days = min(3, day.days(until: end, calendar: calendar))
            goals = [WeekGoal(kind: .days, target: days), WeekGoal(kind: .sets, target: days * 10)]
        } else {
            goals = [WeekGoal(kind: .days, target: min(5, max(2, usual(.days)))),
                     WeekGoal(kind: .sets, target: max(5, usual(.sets) / 5 * 5))]
            // Not for someone who only runs, or only ever trains legs.
            let muscles = recent.map(\.regions.count).sorted()[(recent.count - 1) / 2]
            if muscles > 1 { goals.append(WeekGoal(kind: .muscles, target: muscles)) }
        }
    }

    func contains(_ day: DayKey) -> Bool { day < end }

    /// Counts a workout, and says how many goals it reached.
    mutating func add(_ session: LoggedSession, _ catalog: Catalog) -> Int {
        days.insert(session.day)
        regions.formUnion(session.exercises.filter { !$0.workingSets.isEmpty }.compactMap { catalog[$0.exerciseID]?.trainedRegion })
        var reached = 0
        for i in goals.indices {
            let wasReached = goals[i].isReached
            switch goals[i].kind {
            case .days: goals[i].count = days.count
            case .sets: goals[i].count += session.setCount
            case .muscles: goals[i].count = regions.count
            }
            guard !wasReached, goals[i].isReached else { continue }
            goals[i].session = session.id
            reached += 1
        }
        return reached
    }
}

extension Exercise {
    /// The muscle group a set of it counts for. None for cardio, stretches and the full body.
    var trainedRegion: BodyRegion? {
        Track.Subject.groups(of: self).compactMap { if case .region(let region) = $0 { region } else { nil } }.first
    }
}
