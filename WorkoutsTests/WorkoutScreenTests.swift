// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// The keypad's path through a workout, and the summary's switch.
@MainActor @Suite struct WorkoutScreenTests {
    let world = World(at("2026-12-19", 18))

    private func controller(_ ids: [String], last: [[SetValues]]? = nil) -> WorkoutController {
        let workout = world.workout(ids)
        if let last { world.log(workout, on: "2026-12-17", last) }
        return WorkoutController(engine: world.start(workout))
    }

    private func type(_ digits: Int..., into controller: WorkoutController) {
        for digit in digits { controller.press { $0.digit(digit) } }
    }

    @Test func nextEntersWhatIsShownAndMovesOn() throws {
        let c = controller(["incline-db-press"], last: [[weighted(60, 10), weighted(60, 9)]])
        let exercise = c.engine.current, rows = exercise.rows.map(\.id)
        c.open(.reps, row: rows[0], of: exercise)
        #expect(c.keypad?.display == "10" && c.keypad?.isFresh == true)
        #expect(c.hint == "Last time 10 × 60")
        type(1, 2, into: c)
        c.next()
        #expect(exercise.rows[0].values.reps == 12 && exercise.rows[0].values.weight == nil)
        #expect(c.target == .init(exercise: exercise.id, row: rows[0], field: .weight))
        c.next()
        #expect(exercise.rows[0].values == weighted(60, 12))
        #expect(c.target == .init(exercise: exercise.id, row: rows[1], field: .reps))
        c.next()
        #expect(c.isLast)
        c.next()
        #expect(c.target == nil && c.keypad == nil)
        #expect(exercise.rows[1].values == weighted(60, 9))
    }

    @Test func openingAFieldEntersNothing() {
        let c = controller(["incline-db-press"], last: [[weighted(60, 10)]])
        let exercise = c.engine.current
        c.open(.weight, row: exercise.rows[0].id, of: exercise)
        c.close()
        #expect(exercise.rows[0].values.isEmpty)
    }

    @Test func leavingAFieldKeepsWhatWasTyped() {
        let c = controller(["incline-db-press"], last: [[weighted(60, 10), weighted(60, 9)]])
        let exercise = c.engine.current
        c.open(.weight, row: exercise.rows[0].id, of: exercise)
        type(6, 5, into: c)
        c.open(.reps, row: exercise.rows[1].id, of: exercise)
        #expect(exercise.rows[0].values.weight == 65)
        #expect(c.engine.placeholders(for: exercise)[1].weight == 65)
    }

    @Test func deletingTheOpenRowClosesTheKeypad() {
        let c = controller(["incline-db-press"], last: [[weighted(60, 10), weighted(60, 9)]])
        let exercise = c.engine.current
        c.open(.weight, row: exercise.rows[1].id, of: exercise)
        type(9, 9, into: c)
        c.deleteRow(exercise.rows[1].id, of: exercise)
        #expect(c.target == nil && c.keypad == nil && exercise.rows.count == 1)
        #expect(exercise.rows[0].values.isEmpty)
    }

    @Test func bodyweightStartsFromNoAddedWeight() {
        let c = controller(["pull-up"], last: [[SetValues(reps: 8)]])
        let exercise = c.engine.current
        c.open(.weight, row: exercise.rows[0].id, of: exercise)
        #expect(c.keypad?.display == "BW")
        type(2, 5, into: c)
        #expect(c.keypad?.display == "+25")
        c.open(.reps, row: exercise.rows[0].id, of: exercise)
        c.next()
        #expect(exercise.rows[0].values.weight == 25 && exercise.rows[0].values.reps == 8)
    }

    @Test func theRestWaitsForTheLastNumberOfTheSet() {
        for (id, last) in [("incline-db-press", weighted(60, 10)), ("pull-up", weighted(25, 8))] {
            let world = World(at("2026-12-19", 18)), workout = world.workout([id])
            world.log(workout, on: "2026-12-17", [[last, last]])
            let c = WorkoutController(engine: world.start(workout)), exercise = c.engine.current, row = exercise.rows[0].id
            func phase() -> RestTimer.Phase { c.engine.rest.phase(at: world.now) }
            c.open(.reps, row: row, of: exercise)
            c.next()
            #expect(c.target?.field == .weight && phase() == .idle)
            c.next()
            #expect(exercise.rows[0].values == last && phase() == .running)
        }
    }

    @Test func leavingASetThatCountsStartsItsRest() {
        let c = controller(["pull-up"]), rows = c.engine.current.rows.map(\.id)
        func phase() -> RestTimer.Phase { c.engine.rest.phase(at: world.now) }
        c.open(.reps, row: rows[0], of: c.engine.current)
        type(8, into: c)
        c.open(.weight, row: rows[0], of: c.engine.current)
        #expect(phase() == .idle)
        c.close()
        #expect(phase() == .running)
        // A correction does not start it again.
        c.engine.clearRest()
        c.open(.reps, row: rows[0], of: c.engine.current)
        type(9, into: c)
        c.open(.weight, row: rows[0], of: c.engine.current)
        c.close()
        #expect(phase() == .idle)
    }

    @Test func keepChangesIsOnAndCanBeTurnedBack() throws {
        let app = world.app()
        let workout = app.library.saveWorkout(nil, name: "Upper", exercises: ["incline-db-press", "pull-up"])
        app.library.plan(workout, on: app.today)
        app.start(try #require(app.library.openPlans(on: app.today).first))
        let engine = try #require(app.engine)
        engine.enter(.weight, 60, row: engine.current.rows[0].id, of: engine.current)
        engine.enter(.reps, 10, row: engine.current.rows[0].id, of: engine.current)
        engine.move(from: 0, to: 1)
        app.endWorkout()
        #expect(app.engine == nil && app.ending?.listBefore == ["incline-db-press", "pull-up"])
        #expect(app.keepsChanges && workout.exerciseIDs == ["pull-up", "incline-db-press"])
        app.keepsChanges = false
        #expect(workout.exerciseIDs == ["incline-db-press", "pull-up"])
        app.keepsChanges = true
        #expect(workout.exerciseIDs == ["pull-up", "incline-db-press"])
        app.closeSummary()
        #expect(app.ending == nil && workout.exerciseIDs == ["pull-up", "incline-db-press"])
    }
}
