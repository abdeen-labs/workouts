// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// The one JSON file with everything the user has logged and made. Reading it back restores all of it.
struct ExportFile: Codable, Sendable {
    struct WorkoutEntry: Codable, Sendable { var id: UUID; var name: String; var createdAt: Date; var exercises: ExerciseList }
    struct PlanEntry: Codable, Sendable { var id: UUID; var day: DayKey; var kind: String; var workout: String?; var workoutID: UUID?; var exercises: ExerciseList? }
    struct SetEntry: Codable, Sendable {
        /// Left out for the others.
        var warmUp: Bool?
        var weight: Double?; var weightUnit: String?; var reps: Int?; var seconds: Int?
        var distance: Double?; var distanceUnit: String?; var inclinePercent: Double?
        var speed: Double?; var speedUnit: String?; var level: Double?; var enteredAt: Date?
    }
    struct ExerciseEntry: Codable, Sendable {
        var id: String; var name: String; var type: String; var perSide: Bool; var implements: Int
        /// The same for neighbors that were done in turns.
        var superset: UUID?
        var sets: [SetEntry]
    }
    struct SessionEntry: Codable, Sendable {
        var id: UUID; var workout: String; var workoutID: UUID?; var day: DayKey; var start: Date; var end: Date; var exercises: [ExerciseEntry]
    }
    /// An exercise the user made.
    struct OwnEntry: Codable, Sendable { var createdAt: Date; var removed: Bool; var exercise: CustomExercise }

    var format = 1
    var exportedAt: Date
    /// Days before it are not judged.
    var firstUse: DayKey?
    var ownExercises: [OwnEntry] = []
    /// In seconds, by exercise.
    var restLengths: [String: Int] = [:]
    var workouts: [WorkoutEntry] = []
    var plans: [PlanEntry] = []
    var sessions: [SessionEntry] = []

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    init(exportedAt: Date) { self.exportedAt = exportedAt }

    init(json: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self = try decoder.decode(ExportFile.self, from: json)
    }
}

extension ExportFile.SetEntry {
    init(_ row: SetRow) {
        let v = row.values
        self.init(warmUp: row.isWarmUp ? true : nil, weight: v.weight, weightUnit: v.weightUnit?.rawValue, reps: v.reps, seconds: v.seconds,
                  distance: v.distance, distanceUnit: v.distanceUnit?.rawValue, inclinePercent: v.incline,
                  speed: v.speed, speedUnit: v.speedUnit.map { $0 == .mi ? "mph" : "km/h" }, level: v.level,
                  enteredAt: row.enteredAt)
    }

    var row: SetRow {
        SetRow(isWarmUp: warmUp == true,
               values: SetValues(weight: weight, weightUnit: weightUnit.flatMap(WeightUnit.init), reps: reps, seconds: seconds,
                                 distance: distance, distanceUnit: distanceUnit.flatMap(DistanceUnit.init), incline: inclinePercent,
                                 speed: speed, speedUnit: speedUnit.map { $0 == "mph" ? .mi : .km }, level: level),
               enteredAt: enteredAt)
    }
}

// MARK: From another app

extension ForeignLog {
    /// What an exercise in the file is in the app.
    enum Match: Sendable, Equatable { case known(String), new }

    /// - Parameters:
    ///   - matches: For every name in the file.
    ///   - keepsWorkouts: Also makes a workout of each one that was done more than once.
    func file(_ matches: [String: Match], catalog: Catalog, workouts saved: [(id: UUID, name: String)], keepsWorkouts: Bool, now: Date) -> ExportFile {
        var file = ExportFile(exportedAt: now)
        var made: [String: Exercise] = [:]
        for name in names {
            if case .known(let id) = matches[name], let exercise = catalog[id] { made[name] = exercise; continue }
            let new = newExercise(name)
            file.ownExercises.append(.init(createdAt: now, removed: false, exercise: new))
            made[name] = Exercise(new)
        }
        var workoutIDs = Dictionary(saved.map { ($0.name, $0.id) }) { first, _ in first }
        if keepsWorkouts {
            for name in repeated where workoutIDs[name] == nil {
                guard let last = sessions.last(where: { $0.name == name }) else { continue }
                let groups = last.supersets.map { group in
                    var ids: [String] = []
                    for id in group.compactMap({ made[$0.name]?.id }) where !ids.contains(id) { ids.append(id) }
                    return ids
                }
                let id = UUID()
                workoutIDs[name] = id
                file.workouts.append(.init(id: id, name: name, createdAt: now + Double(file.workouts.count) / 1000, exercises: ExerciseList(groups: groups)))
            }
        }
        file.sessions = sessions.compactMap { session in
            let exercises: [ExportFile.ExerciseEntry] = session.supersets.flatMap { group in
                let superset = group.count > 1 ? UUID() : nil
                return group.compactMap { entry in made[entry.name].flatMap { Self.entry(entry, $0, superset) } }
            }
            guard !exercises.isEmpty else { return nil }
            return .init(id: UUID(), workout: session.name.isEmpty ? String(localized: "Workout") : session.name, workoutID: workoutIDs[session.name],
                         day: DayKey(session.start), start: session.start, end: session.end, exercises: exercises)
        }
        return file
    }

    /// The names of the workouts that were done more than once.
    var repeated: [String] {
        var count: [String: Int] = [:], order: [String] = []
        for name in sessions.map(\.name) where !name.isEmpty {
            count[name, default: 0] += 1
            if count[name] == 2 { order.append(name) }
        }
        return order
    }

    /// Logged the way the exercise is, or the way its numbers ask for where they do not fit it.
    private static func entry(_ entry: Entry, _ exercise: Exercise, _ superset: UUID?) -> ExportFile.ExerciseEntry? {
        // Other apps write help as weight.
        let isAssisted = [entry.name, exercise.name].contains { $0.localizedCaseInsensitiveContains("assisted") }
        func rows(_ kind: ExerciseKind) -> [SetRow] {
            let hasWeight = entry.sets.contains { $0.values.weight != nil }
            return entry.sets.compactMap { set in
                var set = set
                let old = set.values
                set.values = SetValues()
                switch kind {
                case .weighted, .bodyweight:
                    set.values.reps = old.reps
                    let weight = old.weight ?? (hasWeight ? 0 : nil)
                    // No weight on a bodyweight exercise is no number at all.
                    if kind == .bodyweight, isAssisted, let weight, weight > 0 {
                        (set.values.weight, set.values.weightUnit) = (-weight, old.weightUnit ?? .kg)
                    } else if kind == .weighted || weight != 0 { (set.values.weight, set.values.weightUnit) = (weight, weight == nil ? nil : old.weightUnit ?? .kg) }
                case .repsOnly: set.values.reps = old.reps
                case .hold:
                    set.values.seconds = old.seconds
                    if exercise.holdTakesWeight, let weight = old.weight, weight != 0 { (set.values.weight, set.values.weightUnit) = (weight, old.weightUnit) }
                case .cardio:
                    set.values.seconds = old.seconds
                    (set.values.distance, set.values.distanceUnit) = long(old)
                case .carry:
                    (set.values.weight, set.values.weightUnit) = (old.weight ?? 0, old.weightUnit ?? .kg)
                    (set.values.distance, set.values.distanceUnit) = short(old)
                }
                return set.values.counts(as: kind) ? set : nil
            }
        }
        var kind = exercise.kind, sets = rows(kind)
        if sets.isEmpty {
            kind = Self.kind(entry.sets.map(\.values))
            sets = rows(kind)
        }
        guard !sets.isEmpty else { return nil }
        return .init(id: exercise.id, name: exercise.name, type: kind.rawValue, perSide: exercise.isPerSide, implements: exercise.implements,
                     superset: superset, sets: sets.map { .init($0) })
    }

    /// Cardio is in miles or kilometers, a carry in feet or meters.
    private static func long(_ values: SetValues) -> (Double?, DistanceUnit?) {
        guard let distance = values.distance, let unit = values.distanceUnit else { return (nil, nil) }
        return unit == .m ? (distance / 1000, .km) : unit == .ft ? ((distance / 52.8).rounded() / 100, .mi) : (distance, unit)
    }
    private static func short(_ values: SetValues) -> (Double?, DistanceUnit?) {
        guard let distance = values.distance, let unit = values.distanceUnit else { return (nil, nil) }
        return (unit.short.converting(distance, from: unit), unit.short)
    }
}

private extension ForeignLog.Session {
    /// Neighbors of the same superset together.
    var supersets: [[ForeignLog.Entry]] {
        var groups: [[ForeignLog.Entry]] = []
        for entry in entries {
            if let superset = entry.superset, groups.last?.last?.superset == superset { groups[groups.count - 1].append(entry) } else { groups.append([entry]) }
        }
        return groups
    }
}
