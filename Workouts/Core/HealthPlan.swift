// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What the user weighed, and when.
struct BodyMass: Sendable, Equatable {
    var kg: Double
    var day: DayKey

    /// "172.4 lb"
    func text(_ unit: WeightUnit) -> String { "\(Format.plain((unit.fromKg(kg) * 10).rounded() / 10)) \(unit.rawValue)" }
}

/// What to write to Apple Health for a session, worked out without touching HealthKit.
struct HealthPlan: Sendable, Equatable {
    enum Activity: String, Sendable {
        case strength, running, walking, cycling, rowing, elliptical, stairClimbing, mixedCardio, flexibility
    }
    enum DistanceKind: String, Sendable { case walkingRunning, cycling, rowing }

    var activity: Activity
    var start: Date
    var end: Date
    /// Meters.
    var distances: [DistanceKind: Double]
    /// Nil without a body mass.
    var kilocalories: Double?

    init(session: LoggedSession, catalog: Catalog, bodyMassKg: Double?) {
        start = session.start
        end = session.end
        activity = Self.activity(for: session, catalog: catalog)
        distances = [:]
        for exercise in session.exercises where exercise.kind == .cardio {
            guard let kind = catalog[exercise.exerciseID].flatMap(Self.cardioType).flatMap(Self.distanceKind) else { continue }
            let meters = exercise.sets.reduce(0.0) { $0 + ($1.values.distanceUnit?.toMeters($1.values.distance ?? 0) ?? 0) }
            if meters > 0 { distances[kind, default: 0] += meters }
        }
        kilocalories = bodyMassKg.map { mass in
            Self.shares(of: session).reduce(0.0) { $0 + (catalog[$1.exerciseID]?.met ?? 0) * mass * $1.seconds / 3600 }
        }
    }

    static func activity(for session: LoggedSession, catalog: Catalog) -> Activity {
        let exercises = session.exercises.filter { !$0.sets.isEmpty }.compactMap { catalog[$0.exerciseID] }
        if exercises.contains(where: { $0.category != "cardio" && !$0.isStretch }) { return .strength }
        let cardio = Set(exercises.filter { $0.category == "cardio" }.map { cardioType($0) ?? .mixedCardio })
        if cardio.isEmpty { return .flexibility }
        return cardio.count == 1 ? cardio.first! : .mixedCardio
    }

    static func cardioType(_ exercise: Exercise) -> Activity? {
        guard exercise.kind == .cardio else { return nil }
        switch exercise.equipment {
        case "bicycle", "stationary_bike", "air_bike": return .cycling
        case "rower": return .rowing
        case "elliptical": return .elliptical
        case "stair_climber": return .stairClimbing
        case "treadmill", nil: return exercise.id.contains("walk") ? .walking : .running
        default: return .mixedCardio
        }
    }

    private static func distanceKind(_ activity: Activity) -> DistanceKind? {
        switch activity {
        case .running, .walking: .walkingRunning
        case .cycling: .cycling
        case .rowing: .rowing
        default: nil
        }
    }

    /// Splits the session between its exercises: clocked sets keep their own time, and what is left goes to the
    /// others by number of sets. The shares always add up to the whole session.
    static func shares(of session: LoggedSession) -> [(exerciseID: String, seconds: Double)] {
        let timed = session.exercises.map { exercise in
            exercise.kind.isTimed ? Double(exercise.sets.reduce(0) { $0 + ($1.values.seconds ?? 0) }) : 0
        }
        let sets = session.exercises.map { $0.kind.isTimed ? 0 : $0.sets.count }
        let clocked = timed.reduce(0, +), count = sets.reduce(0, +)
        let total = session.duration
        // With nothing but clocked sets, or clocks that ran longer than the session, scale them to fit it.
        let scale = clocked > 0 && (count == 0 || clocked > total) ? total / clocked : 1
        let left = max(0, total - clocked * scale)
        return session.exercises.indices.map { i in
            (session.exercises[i].exerciseID, timed[i] * scale + (count > 0 ? left * Double(sets[i]) / Double(count) : 0))
        }
    }
}
