// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// The one JSON file with everything the user has logged.
struct ExportFile: Codable {
    struct WorkoutEntry: Codable { var id: UUID; var name: String; var exercises: [String] }
    struct PlanEntry: Codable { var day: DayKey; var kind: String; var workout: String? }
    struct SetEntry: Codable {
        var weight: Double?; var weightUnit: String?; var reps: Int?; var seconds: Int?
        var distance: Double?; var distanceUnit: String?; var inclinePercent: Double?
        var speed: Double?; var speedUnit: String?; var level: Double?; var enteredAt: Date?
    }
    struct ExerciseEntry: Codable {
        var id: String; var name: String; var type: String; var perSide: Bool; var implements: Int; var sets: [SetEntry]
    }
    struct SessionEntry: Codable {
        var id: UUID; var workout: String; var day: DayKey; var start: Date; var end: Date; var exercises: [ExerciseEntry]
    }

    var format = 1
    var exportedAt: Date
    var workouts: [WorkoutEntry]
    var plans: [PlanEntry]
    var sessions: [SessionEntry]

    @MainActor
    init(_ library: Library) {
        exportedAt = library.now()
        workouts = library.workouts.map { WorkoutEntry(id: $0.id, name: $0.name, exercises: $0.exerciseIDs) }
        plans = library.plans.sorted { $0.key < $1.key }.flatMap { day, items in
            items.map { PlanEntry(day: day, kind: $0.isRest ? "rest" : "workout", workout: $0.isRest ? nil : $0.name) }
        }
        sessions = library.history.sessions.map { session in
            SessionEntry(id: session.id, workout: session.name, day: session.day, start: session.start, end: session.end,
                         exercises: session.exercises.map { exercise in
                ExerciseEntry(id: exercise.exerciseID, name: library.catalog[exercise.exerciseID]?.name ?? exercise.exerciseID,
                              type: exercise.kind.rawValue, perSide: exercise.isPerSide, implements: exercise.implements,
                              sets: exercise.sets.map { SetEntry($0) })
            })
        }
    }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}

extension ExportFile.SetEntry {
    init(_ row: SetRow) {
        let v = row.values
        self.init(weight: v.weight, weightUnit: v.weightUnit?.rawValue, reps: v.reps, seconds: v.seconds,
                  distance: v.distance, distanceUnit: v.distanceUnit?.rawValue, inclinePercent: v.incline,
                  speed: v.speed, speedUnit: v.speedUnit.map { $0 == .mi ? "mph" : "km/h" }, level: v.level,
                  enteredAt: row.enteredAt)
    }
}
