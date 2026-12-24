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
    /// `load` is for a bodyweight exercise once weight was added or taken off in any set. Until then it is `reps`.
    enum Measure: Sendable, Equatable { case bestSet, load, reps, time, distance }

    /// What someone weighs when Apple Health does not say. It only puts sets in order and is never shown.
    static let usualBodyKg = 75.0

    var measure: Measure
    /// Comparable across units: estimated one-rep max in kg, seconds, or meters. For a bodyweight exercise the max includes the body.
    var score: Double
    /// The set it came from, in the units it was entered in.
    var values: SetValues

    /// What could be lifted once, in kilograms, by Epley's formula. A single is not an estimate.
    static func estimatedMax(_ values: SetValues) -> Double? {
        guard let weight = values.weight, let reps = values.reps, reps > 0 else { return nil }
        return estimatedMax((values.weightUnit ?? .kg).toKg(weight), reps)
    }

    private static func estimatedMax(_ kg: Double, _ reps: Int) -> Double { kg * (reps == 1 ? 1 : 1 + Double(reps) / 30) }

    static func of(_ exercise: LoggedExercise, bodyKg: Double? = nil) -> Headline? { of([exercise], bodyKg: bodyKg) }

    /// The best across several sessions of the same exercise. Distance wins over time whenever any was entered. The body weight has to be
    /// the same for every set that is compared: with one for each day, losing weight would turn 11 pull-ups into less than 10.
    static func of(_ exercises: [LoggedExercise], bodyKg: Double? = nil) -> Headline? {
        guard let last = exercises.last else { return nil }
        let kind = last.kind
        let sets = exercises.flatMap(\.workingSets).map(\.values).filter { $0.counts(as: kind) }
        func best(_ measure: Measure, _ score: (SetValues) -> Double?) -> Headline? {
            sets.compactMap { values in score(values).map { Headline(measure: measure, score: $0, values: values) } }
                .max { $0.score < $1.score }
        }
        switch kind {
        case .weighted: return best(.bestSet, estimatedMax)
        case .bodyweight:
            return best(sets.contains { ($0.weight ?? 0) != 0 } ? .load : .reps) { values in
                let added = (values.weightUnit ?? .kg).toKg(values.weight ?? 0) * Double(last.implements)
                return values.reps.map { estimatedMax(max(0, (bodyKg ?? usualBodyKg) + added), $0) }
            }
        case .repsOnly: return best(.reps) { $0.reps.map(Double.init) }
        case .hold: return best(.time) { $0.seconds.map(Double.init) }
        case .cardio, .carry:
            return best(.distance) { values in
                guard let distance = values.distance, distance > 0, let unit = values.distanceUnit else { return nil }
                return unit.toMeters(distance)
            } ?? best(.time) { $0.seconds.map(Double.init) }
        }
    }

    /// Whether their scores say the same kind of thing. A bodyweight exercise is scored one way, with weight added or without.
    func compares(with other: Headline) -> Bool {
        measure == other.measure || [[.load, .reps], [.reps, .load]].contains([measure, other.measure])
    }
}

extension History {
    /// One headline per session, oldest first, all with the same measure so they can share a line.
    func headlines(for exerciseID: String) -> [(session: LoggedSession, headline: Headline)] {
        guard let best = best(for: exerciseID) else { return [] }
        return entries(for: exerciseID).compactMap { entry in
            guard var headline = Headline.of(entry.exercise, bodyKg: bodyKg), headline.compares(with: best) else { return nil }
            headline.measure = best.measure
            return (entry.session, headline)
        }
    }

    func best(for exerciseID: String) -> Headline? { Headline.of(entries(for: exerciseID).map(\.exercise), bodyKg: bodyKg) }

    /// When the best was set, not when it was matched.
    func bestDay(for exerciseID: String) -> DayKey? {
        headlines(for: exerciseID).max { $0.headline.score < $1.headline.score }?.session.day
    }

    /// The exercises whose headline beat everything before this session. A first time is not an improvement.
    func bests(in session: LoggedSession) -> [(exerciseID: String, headline: Headline)] {
        sessions.firstIndex { $0.id == session.id }.map { bests(upTo: $0)[$0] } ?? []
    }

    /// The same for each session, up to the one at this index.
    func bests(upTo end: Int) -> [[(exerciseID: String, headline: Headline)]] {
        var best: [String: Headline] = [:]
        return sessions.prefix(end + 1).map { session in
            var seen: Set<String> = []
            return session.exercises.compactMap { exercise in
                let id = exercise.exerciseID
                guard seen.insert(id).inserted,
                      let now = Headline.of(session.exercises.filter { $0.exerciseID == id }, bodyKg: bodyKg) else { return nil }
                guard let old = best[id], now.compares(with: old) else {
                    // The first distance takes over from the times before it, and a time says nothing about a distance.
                    if !(now.measure == .time && best[id]?.measure == .distance) { best[id] = now }
                    return nil
                }
                guard now.score > old.score + 1e-9 else { return nil }
                best[id] = now
                return (id, now)
            }
        }
    }
}
