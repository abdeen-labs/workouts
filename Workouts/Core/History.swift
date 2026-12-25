// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

struct LoggedExercise: Sendable, Identifiable, Equatable {
    var id: UUID
    var exerciseID: String
    var kind: ExerciseKind
    var implements: Int
    var isPerSide: Bool
    /// The same for the exercises that were done in turns with this one. Nil when there were none.
    var superset: UUID? = nil
    /// Entered sets only.
    var sets: [SetRow]

    /// Those that count toward totals and bests.
    var workingSets: [SetRow] { sets.filter { !$0.isWarmUp } }
}

struct LoggedSession: Sendable, Identifiable, Equatable {
    var id: UUID
    var workoutID: UUID?
    var name: String
    var day: DayKey
    var start: Date
    var end: Date
    var exercises: [LoggedExercise]
    /// What the user weighed that day, from Apple Health. Looked up when the log is read, never saved.
    var bodyKg: Double? = nil
    /// Empty when none was measured.
    var heart = HeartRate()

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
    /// Without warm-ups.
    var setCount: Int { exercises.reduce(0) { $0 + $1.workingSets.count } }

    func weighed(_ weights: BodyWeights) -> LoggedSession {
        var session = self
        session.bodyKg = weights.kg(on: day)
        return session
    }
}

/// Everything that was logged, oldest first.
struct History: Sendable {
    private(set) var sessions: [LoggedSession] = []
    /// What the user weighs now, from Apple Health. Every set of a bodyweight exercise is compared with it.
    var bodyKg: Double? { sessions.last?.bodyKg }
    /// Indices into `sessions`, oldest first, for each exercise.
    private var index: [String: [(session: Int, exercise: Int)]] = [:]

    init(_ sessions: [LoggedSession] = []) {
        self.sessions = sessions.sorted { $0.start < $1.start }
        for (s, session) in self.sessions.enumerated() {
            for (e, exercise) in session.exercises.enumerated() where !exercise.workingSets.isEmpty {
                index[exercise.exerciseID, default: []].append((s, e))
            }
        }
    }

    subscript(id: UUID) -> LoggedSession? { sessions.first { $0.id == id } }

    func sessions(on day: DayKey) -> [LoggedSession] { sessions.filter { $0.day == day } }

    /// The exercise's entries, oldest first. Not those with nothing but warm-ups.
    func entries(for exerciseID: String) -> [(session: LoggedSession, exercise: LoggedExercise)] {
        (index[exerciseID] ?? []).map { (sessions[$0.session], sessions[$0.session].exercises[$0.exercise]) }
    }

    /// Last time's sets with their warm-ups: the last session in which the user entered any for this exercise.
    func lastSets(for exerciseID: String) -> [SetRow] {
        guard let last = index[exerciseID]?.last else { return [] }
        return sessions[last.session].exercises[last.exercise].sets
    }

    /// Exercise ids, most recently done first.
    var recentExerciseIDs: [String] {
        index.map { ($0.key, $0.value.last!.session, $0.value.last!.exercise) }
            .sorted { ($0.1, -$0.2) > ($1.1, -$1.2) }
            .map(\.0)
    }

    func last(workoutID: UUID) -> LoggedSession? { sessions.last { $0.workoutID == workoutID } }
}
