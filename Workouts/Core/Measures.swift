// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

enum Volume {
    /// Weight × reps × implements × 2 if per side, in kilograms. A bodyweight set lifts the user's body weight plus what
    /// was added, less any assistance. Without a body weight it counts only what was added.
    static func kg(_ values: SetValues, kind: ExerciseKind, implements: Int, isPerSide: Bool, bodyKg: Double?) -> Double {
        guard kind == .weighted || kind == .bodyweight, let reps = values.reps, reps > 0 else { return 0 }
        let added = values.weight.map { (values.weightUnit ?? .kg).toKg($0) * Double(implements) }
        let load = if kind == .bodyweight, let bodyKg { bodyKg + (added ?? 0) } else { added ?? 0 }
        return max(0, load) * Double(reps) * (isPerSide ? 2 : 1)
    }

    static func kg(_ exercise: LoggedExercise, bodyKg: Double?) -> Double {
        exercise.workingSets.reduce(0) {
            $0 + kg($1.values, kind: exercise.kind, implements: exercise.implements, isPerSide: exercise.isPerSide, bodyKg: bodyKg)
        }
    }

    static func kg(_ session: LoggedSession) -> Double { session.exercises.reduce(0) { $0 + kg($1, bodyKg: session.bodyKg) } }
}

/// The one number each exercise is followed by.
struct Headline: Sendable, Equatable {
    enum Measure: Sendable, Equatable { case bestSet, reps, time, distance }

    var measure: Measure
    /// Comparable across units: estimated one-rep max in kg, reps, seconds, or meters.
    var score: Double
    /// The set it came from, in the units it was entered in.
    var values: SetValues

    /// What could be lifted once, in kilograms, by Epley's formula. A single is not an estimate.
    static func estimatedMax(_ values: SetValues) -> Double? {
        guard let weight = values.weight, let reps = values.reps, reps > 0 else { return nil }
        return (values.weightUnit ?? .kg).toKg(weight) * (reps == 1 ? 1 : 1 + Double(reps) / 30)
    }

    static func of(_ exercise: LoggedExercise) -> Headline? { of([exercise]) }

    /// The best across several sessions of the same exercise. Distance wins over time whenever any was entered.
    static func of(_ exercises: [LoggedExercise]) -> Headline? {
        guard let kind = exercises.last?.kind else { return nil }
        let sets = exercises.flatMap(\.workingSets).map(\.values).filter { $0.counts(as: kind) }
        func best(_ measure: Measure, _ score: (SetValues) -> Double?) -> Headline? {
            sets.compactMap { values in score(values).map { Headline(measure: measure, score: $0, values: values) } }
                .max { $0.score < $1.score }
        }
        switch kind {
        case .weighted: return best(.bestSet, estimatedMax)
        case .bodyweight, .repsOnly: return best(.reps) { $0.reps.map(Double.init) }
        case .hold: return best(.time) { $0.seconds.map(Double.init) }
        case .cardio, .carry:
            return best(.distance) { values in
                guard let distance = values.distance, distance > 0, let unit = values.distanceUnit else { return nil }
                return unit.toMeters(distance)
            } ?? best(.time) { $0.seconds.map(Double.init) }
        }
    }
}

extension History {
    /// One headline per session, oldest first, all with the same measure so they can share a line.
    func headlines(for exerciseID: String) -> [(session: LoggedSession, headline: Headline)] {
        let all = entries(for: exerciseID).compactMap { entry in Headline.of(entry.exercise).map { (entry.session, $0) } }
        guard let measure = best(for: exerciseID)?.measure else { return [] }
        return all.filter { $0.1.measure == measure }
    }

    func best(for exerciseID: String) -> Headline? { Headline.of(entries(for: exerciseID).map(\.exercise)) }

    /// The exercises whose headline beat everything before this session. A first time is not an improvement.
    func bests(in session: LoggedSession) -> [(exerciseID: String, headline: Headline)] {
        let earlier = before(session)
        var seen: Set<String> = []
        return session.exercises.compactMap { exercise in
            guard seen.insert(exercise.exerciseID).inserted,
                  let now = Headline.of(session.exercises.filter { $0.exerciseID == exercise.exerciseID }),
                  let old = earlier.best(for: exercise.exerciseID),
                  now.measure == old.measure, now.score > old.score + 1e-9 else { return nil }
            return (exercise.exerciseID, now)
        }
    }
}
