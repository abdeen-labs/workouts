// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What a model can ask for in a chat. Names, days and numbers are as the model wrote them.
enum CoachRequest: Sendable, Equatable {
    struct Day: Sendable, Equatable {
        var day: String
        /// All the workouts the day should have. None clears it.
        var workouts: [String] = []
        var isRest = false
    }

    /// An empty text does not narrow it down.
    case findExercises(words: String, muscle: String, equipment: String)
    case showExercise(String)
    /// An empty day leaves that end open.
    case showLog(from: String, to: String)
    /// An entry is one exercise, or several joined by " + " for a superset.
    case createWorkout(name: String, exercises: [String])
    /// An empty name or list stays as it is.
    case changeWorkout(String, name: String, exercises: [String])
    case deleteWorkout(String)
    /// For one the app does not have. How it is logged is one of `CoachActions.kinds`.
    case createExercise(name: String, logged: String, muscles: [String], helping: [String], equipment: String, isPerSide: Bool)
    case plan([Day])
    case startWorkout(String)
    case setRest(exercise: String, seconds: Int)
    /// One they did. An empty name is the only one of that day.
    case deleteLogged(day: String, workout: String)
    case correctSet(day: String, exercise: String, set: Int, isWarmUp: Bool = false, numbers: [SetField: Double])
}

/// Something the Coach did, or asks to do. Kept with the answer it belongs to, as values, so it can still be shown when what
/// it is about is gone.
struct CoachChange: Codable, Sendable, Equatable, Identifiable {
    struct List: Codable, Sendable, Equatable {
        var name: String
        var exercises: ExerciseList
        var exerciseIDs: [String] { exercises.ids }
    }

    struct Planned: Codable, Sendable, Equatable {
        /// Nil is a rest day.
        var workoutID: UUID?
        var name: String
    }

    struct Day: Codable, Sendable, Equatable {
        var day: DayKey
        var before: [Planned]
        var after: [Planned]
    }

    /// What was entered wrong in one set of the log.
    struct Correction: Codable, Sendable, Equatable {
        var session: UUID
        var exercise: UUID
        var row: UUID
        var exerciseID: String
        var kind: ExerciseKind
        var day: DayKey
        /// Counted from one.
        var set: Int
        var before: SetValues
        var numbers: [SetField: Double]

        var after: SetValues {
            var values = before
            values.correct(numbers)
            return values
        }
    }

    /// A workout in the log.
    struct Done: Codable, Sendable, Equatable {
        var session: UUID
        var name: String
        var day: DayKey
        var duration: TimeInterval
    }

    enum Kind: Codable, Sendable, Equatable {
        case created(UUID, List)
        case changed(UUID, before: List, after: List)
        case deleted(UUID, List)
        case exercise(CustomExercise)
        case planned([Day])
        case rest(exerciseID: String, before: Int, after: Int)
        case corrected(Correction)
        case erased(Done)

        /// What cannot be brought back waits for the user.
        var needsConfirmation: Bool {
            switch self {
            case .deleted, .corrected, .erased: true
            case .created, .changed, .exercise, .planned, .rest: false
            }
        }
    }

    enum State: String, Codable, Sendable { case asking, done, undone, declined }

    var id = UUID()
    var kind: Kind
    var state: State

    init(_ kind: Kind) {
        self.kind = kind
        state = kind.needsConfirmation ? .asking : .done
    }

    func with(_ state: State) -> CoachChange {
        var change = self
        change.state = state
        return change
    }
}

extension CoachSummary {
    /// Names to call each workout by: a second "Push" is "Push (2)".
    static func labels(_ names: [String]) -> [String] {
        var used: Set<String> = []
        return names.map { name in
            var label = name, count = 2
            while !used.insert(label.lowercased()).inserted {
                label = "\(name) (\(count))"
                count += 1
            }
            return label
        }
    }

    /// What a chat needs on top of the log, to change things in the app.
    static func chat(workouts: [(label: String, exercises: ExerciseList)], catalog: Catalog, today: DayKey, changes: [CoachChange]) -> String {
        var lines = ["COMING DAYS", (0..<14).map { today.adding($0) }.map { "\($0) \(weekday($0))" }.joined(separator: ", ")]
        lines += ["", "SAVED WORKOUTS (their exercises in order, those of a superset joined by +)"]
        lines += workouts.isEmpty ? ["none yet"] : workouts.map { "\($0.label): \(names($0.exercises, catalog))" }
        if !changes.isEmpty {
            lines += ["", "WHAT YOU DID IN THIS CHAT (oldest first; do not do it again unless they ask)"]
            lines += changes.map { "\(describe($0.kind, catalog)): \(state($0))" }
        }
        return lines.joined(separator: "\n")
    }

    static func names(_ exercises: ExerciseList, _ catalog: Catalog) -> String {
        exercises.groups.map { $0.compactMap { catalog[$0]?.name }.joined(separator: " + ") }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The sets of an exercise as they were logged, the warm-ups marked.
    static func sets(_ exercise: LoggedExercise, _ units: UnitPreference) -> String {
        exercise.sets.map { ($0.isWarmUp ? "warm-up " : "") + Format.set($0.values, kind: exercise.kind, units: units) }.joined(separator: "; ")
    }

    static func names(_ planned: [CoachChange.Planned]) -> String {
        planned.isEmpty ? "nothing" : planned.map { $0.workoutID == nil ? "rest day" : $0.name }.joined(separator: ", ")
    }

    private static func describe(_ kind: CoachChange.Kind, _ catalog: Catalog) -> String {
        switch kind {
        case .created(_, let list): "Created the workout \(list.name)"
        case .changed(_, let before, let after):
            before.name == after.name ? "Changed the workout \(after.name)" : "Changed the workout \(before.name), now called \(after.name)"
        case .deleted(_, let list): "Delete the workout \(list.name)"
        case .exercise(let exercise): "Added the exercise \(exercise.name)"
        case .planned(let days): "Planned " + days.map { "\($0.day) \(names($0.after))" }.joined(separator: "; ")
        case .rest(let id, _, let after): "Set the rest for \(catalog[id]?.name ?? id) to \(after) seconds"
        case .erased(let done): "Delete the logged workout \(done.name) of \(done.day)"
        case .corrected(let set):
            "Correct set \(set.set) of \(catalog[set.exerciseID]?.name ?? set.exerciseID) on \(set.day): "
                + set.numbers.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.rawValue) \(Format.plain($1))" }.joined(separator: ", ")
        }
    }

    private static func state(_ change: CoachChange) -> String {
        switch change.state {
        case .asking: "waiting for them to tap the button"
        case .done: "done"
        case .undone: "they undid it"
        case .declined: "they said no"
        }
    }
}
