// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import SwiftData

/// Everything in and out of the library as one file.
extension Library {
    /// A workout that is still running is not in it.
    func export() -> ExportFile {
        var file = ExportFile(exportedAt: now())
        file.firstUse = firstUse
        file.ownExercises = fetch(OwnExercise.self).sorted { $0.createdAt < $1.createdAt }
            .map { .init(createdAt: $0.createdAt, removed: $0.isRemoved, exercise: $0.details) }
        file.restLengths = Dictionary(fetch(RestLength.self).map { ($0.exerciseID, $0.seconds) }) { first, _ in first }
        file.workouts = workouts.map { .init(id: $0.id, name: $0.name, createdAt: $0.createdAt, exercises: $0.exercises) }
        // Where a plan was started, there is a session instead.
        file.plans = plans.keys.sorted().flatMap(openPlans).map { item in
            .init(id: item.id, day: item.day, kind: item.isRest ? "rest" : "workout", workout: item.isRest ? nil : item.name,
                  workoutID: item.workoutID, exercises: item.isRest ? nil : item.exercises)
        }
        file.sessions = history.sessions.map { session in
            .init(id: session.id, workout: session.name, workoutID: session.workoutID, day: session.day, start: session.start, end: session.end,
                  exercises: session.exercises.map { exercise in
                .init(id: exercise.exerciseID, name: catalog[exercise.exerciseID]?.name ?? exercise.exerciseID, type: exercise.kind.rawValue,
                      perSide: exercise.isPerSide, implements: exercise.implements, superset: exercise.superset, sets: exercise.sets.map { .init($0) })
            }, heartRate: .init(session.heart))
        }
        return file
    }

    /// The sessions of a file that are not in the log yet. One that started in the same minute is the same one.
    func new(in file: ExportFile) -> [ExportFile.SessionEntry] {
        let file = file.checked
        let ids = Set(history.sessions.map(\.id)), starts = Set(history.sessions.map { Self.minute($0.start) })
        return file.sessions.filter { !ids.contains($0.id) && !starts.contains(Self.minute($0.start)) }
    }

    private static func minute(_ date: Date) -> Int { Int((date.timeIntervalSinceReferenceDate / 60).rounded(.down)) }

    /// Adds what a file has and the library does not. Nothing that is there is changed, so the same file can be read twice.
    func add(_ file: ExportFile) {
        let file = file.checked
        let own = Set(fetch(OwnExercise.self).map(\.id))
        for entry in file.ownExercises where !own.contains(entry.exercise.id) {
            let exercise = OwnExercise(entry.exercise, createdAt: entry.createdAt)
            exercise.isRemoved = entry.removed
            context.insert(exercise)
        }
        let rested = Set(fetch(RestLength.self).map(\.exerciseID))
        for (id, seconds) in file.restLengths where !rested.contains(id) && RestTimer.lengths.contains(seconds) {
            context.insert(RestLength(exerciseID: id, seconds: seconds))
        }
        let saved = Set(workouts.map(\.id))
        // The file has whole seconds, and workouts are kept in the order they were made.
        for (i, entry) in file.workouts.enumerated() where !saved.contains(entry.id) && !entry.exercises.isEmpty {
            context.insert(Workout(id: entry.id, name: entry.name, exercises: entry.exercises, createdAt: entry.createdAt + Double(i) / 1000))
        }
        let sessions = new(in: file)
        for entry in sessions {
            let groups = entry.exercises.supersets(\.superset).map { $0.map(\.id) }
            let session = Session(id: entry.id, workoutID: entry.workoutID, name: entry.workout, exercises: ExerciseList(groups: groups),
                                  startedAt: entry.start, day: entry.day)
            session.endedAt = max(entry.start, entry.end)
            if let heart = entry.heartRate?.heart { session.heart = heart }
            context.insert(session)
            for (order, exercise) in entry.exercises.enumerated() {
                let item = SessionExercise(entry: exercise, order: order)
                context.insert(item)
                item.session = session
            }
        }
        // A rest day and a workout cannot share a day, so what is there already stays alone.
        let taken = Set(plans.filter { !$0.value.isEmpty }.keys).union(history.sessions.map(\.day)).union(active.map { [$0.day] } ?? [])
        for (i, entry) in file.plans.enumerated() where !taken.contains(entry.day) {
            context.insert(PlanItem(id: entry.id, day: entry.day, name: entry.workout, workoutID: entry.workoutID, exercises: entry.exercises,
                                    createdAt: now() + Double(i) / 1000))
        }
        if let first = file.firstUse { firstUse = min(firstUse, first) }
        save()
        reload()
    }

    private func fetch<Model: PersistentModel>(_: Model.Type) -> [Model] { (try? context.fetch(FetchDescriptor<Model>())) ?? [] }
}
