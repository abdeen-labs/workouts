// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import SwiftData
@testable import Workouts

let catalog = try! Catalog.bundled()
let lb = UnitPreference(weight: .lb, distance: .mi)
let kg = UnitPreference(weight: .kg, distance: .km)

/// A Gregorian calendar with a fixed zone and first weekday, so tests do not depend on the machine.
func calendar(firstWeekday: Int = 2, zone: String = "America/New_York") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.firstWeekday = firstWeekday
    return calendar
}

func day(_ text: String) -> DayKey { DayKey(text)! }

/// A local time on a day, e.g. `at("2026-12-19", 18, 24)`.
func at(_ text: String, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
    let d = day(text)
    return Calendar.current.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: hour, minute: minute, second: second))!
}

func weighted(_ weight: Double?, _ reps: Int?, _ unit: WeightUnit = .lb) -> SetValues {
    SetValues(weight: weight, weightUnit: weight == nil ? nil : unit, reps: reps)
}

func logged(_ id: String, _ sets: [SetValues]) -> LoggedExercise {
    let exercise = catalog[id]!
    return LoggedExercise(id: UUID(), exerciseID: id, kind: exercise.kind, implements: exercise.implements,
                          isPerSide: exercise.isPerSide, sets: sets.map { SetRow(values: $0) })
}

func session(_ on: String, _ exercises: [LoggedExercise], minutes: Double = 60, workoutID: UUID? = nil, hour: Int = 9) -> LoggedSession {
    let start = at(on, hour)
    return LoggedSession(id: UUID(), workoutID: workoutID, name: "Test", day: day(on), start: start,
                         end: start.addingTimeInterval(minutes * 60), exercises: exercises)
}

/// A library in memory with a clock the test moves.
@MainActor
final class World {
    var now: Date
    let container: ModelContainer
    private(set) var library: Library!
    var units = lb

    init(_ now: Date, firstUse: String = "2026-01-01") {
        self.now = now
        container = try! Store.container(inMemory: true)
        library = Library(context: container.mainContext, catalog: catalog, firstUse: day(firstUse)) { [unowned self] in self.now }
    }

    func advance(_ seconds: TimeInterval) { now += seconds }

    /// The whole app on this data. Tests run inside the real app, so its settings, keys and files are none of the user's.
    func app(weighIns: (() async -> [BodyMass])? = nil, meals: ((DayKey, DayKey) async -> [NutritionDay])? = nil,
             notifications: NotificationAccess = .init { true } isDenied: { false }, defaults: UserDefaults? = nil, heart: (any HeartSource)? = nil) -> AppModel {
        let name = "tests.\(UUID().uuidString)"
        return AppModel(container: container, catalog: catalog, defaults: defaults ?? UserDefaults(suiteName: name)!, heart: heart, keys: KeyStore(service: name),
                        weighIns: weighIns, meals: meals, notifications: notifications, folder: .temporaryDirectory.appending(path: name), now: { [unowned self] in now })
    }

    func workout(_ ids: [String]) -> Workout { workout("Upper Body", ids) }

    func workout(_ name: String, _ ids: [String]) -> Workout {
        library.saveWorkout(nil, name: name, exercises: ExerciseList(ids))
    }

    func start(_ workout: Workout, plan: PlanItem? = nil) -> SessionEngine {
        SessionEngine.start(workout, plan: plan, library: library, units: units)!
    }

    /// What a relaunch does: new objects from the same store.
    func relaunch() -> SessionEngine? {
        let context = ModelContext(container)
        library = Library(context: context, catalog: catalog, firstUse: day("2026-01-01")) { [unowned self] in self.now }
        return library.active.map { SessionEngine(session: $0, library: library, units: units) }
    }

    /// Logs a finished session in the past of the world's clock.
    @discardableResult
    func log(_ workout: Workout, on: String, _ sets: [[SetValues]]) -> LoggedSession {
        let back = now
        now = at(on, 9)
        let engine = start(workout)
        for (exercise, values) in zip(engine.exercises, sets) {
            while exercise.rows.count < values.count { engine.addRow(to: exercise) }
            for (row, value) in zip(exercise.rows, values) {
                for field in engine.info(exercise)!.fields { engine.enter(field, value.number(field), row: row.id, of: exercise) }
            }
        }
        now = at(on, 10)
        let ending = engine.end()!
        now = back
        return ending.logged
    }
}
