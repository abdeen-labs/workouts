// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// The main button of a running workout, moving a plan, and the name of a new workout.
@MainActor @Suite struct FlowTests {
    let world = World(at("2026-12-19", 18))

    private func controller(_ ids: [String], last: [[SetValues]]? = nil) -> WorkoutController {
        let workout = world.workout(ids)
        if let last { world.log(workout, on: "2026-12-17", last) }
        return WorkoutController(engine: world.start(workout))
    }

    // MARK: The main button

    @Test func theButtonGoesThroughTheWholeWorkout() throws {
        let c = controller(["incline-db-press", "high-plank"], last: [[weighted(60, 10), weighted(60, 9)], [SetValues(seconds: 45)]])
        let press = c.engine.exercises[0], plank = c.engine.exercises[1]
        #expect(c.step == .log(row: press.rows[0].id, weighted(60, 10)))
        c.perform(c.step)
        #expect(press.rows[0].values == weighted(60, 10) && press.rows[1].values.isEmpty)
        #expect(c.step == .log(row: press.rows[1].id, weighted(60, 9)))
        c.perform(c.step)
        #expect(c.step == .go(to: plank.id))
        c.engine.show(plank)
        #expect(c.step == .startClock(row: plank.rows[0].id))
        c.perform(c.step)
        #expect(c.step == .stopClock)
        world.advance(30)
        c.perform(c.step)
        #expect(plank.rows[0].values.seconds == 30)
        #expect(c.step == .finish)
    }

    @Test func withoutLastTimeItAsksForTheNumbers() {
        let c = controller(["incline-db-press"]), exercise = c.engine.current, row = exercise.rows[0].id
        #expect(c.step == .enter(row: row, .reps))
        c.perform(c.step)
        #expect(c.target == .init(exercise: exercise.id, row: row, field: .reps))
        c.press { $0.digit(8) }
        c.close()
        #expect(c.step == .enter(row: row, .weight))
    }

    @Test func aTypedNumberIsLoggedWithTheRestOfLastTime() {
        let c = controller(["incline-db-press"], last: [[weighted(60, 10)]])
        let exercise = c.engine.current, row = exercise.rows[0].id
        c.open(.reps, row: row, of: exercise)
        c.press { $0.digit(7) }
        c.close()
        #expect(c.step == .log(row: row, weighted(60, 7)))
        c.perform(c.step)
        #expect(exercise.rows[0].values == weighted(60, 7))
    }

    @Test func itGoesBackToWhatWasSkipped() {
        let c = controller(["incline-db-press", "pull-up"], last: [[weighted(60, 10)], [SetValues(reps: 8)]])
        c.engine.show(c.engine.exercises[1])
        c.perform(c.step)
        #expect(c.step == .go(to: c.engine.exercises[0].id))
    }

    @Test func aClearedSetIsOpenAgainAndNeedsNoRest() {
        let c = controller(["incline-db-press"], last: [[weighted(60, 10), weighted(60, 9)]])
        let exercise = c.engine.current, row = exercise.rows[0].id
        c.perform(c.step)
        #expect(c.engine.rest.phase(at: world.now) == .running)
        c.engine.clear(row: row, of: exercise)
        #expect(exercise.rows[0].values.isEmpty && exercise.rows[0].enteredAt == nil)
        #expect(c.engine.rest.phase(at: world.now) == .idle)
        #expect(c.step == .log(row: row, weighted(60, 10)))
    }

    @Test func aRestLengthIsKeptForTheExercise() {
        let c = controller(["incline-db-press", "pull-up"], last: [[weighted(60, 10)], [SetValues(reps: 8)]])
        c.perform(c.step)
        c.engine.setRestLength(90, for: c.engine.exercises[0])
        #expect(c.engine.rest.length == 90 && world.library.restLength(for: "incline-db-press") == 90)
        // The other one is not being rested from.
        c.engine.setRestLength(180, for: c.engine.exercises[1])
        #expect(c.engine.rest.length == 90 && world.library.restLength(for: "pull-up") == 180)
    }

    // MARK: Moving a plan

    @Test func aPlanMovesToAnotherDay() throws {
        let workout = world.workout(["pull-up"]), today = day("2026-12-19"), monday = day("2026-12-21")
        let item = try #require(world.library.plan(workout, on: today))
        #expect(world.library.move(item, workout, to: monday))
        #expect(world.library.openPlans(on: today).isEmpty)
        #expect(world.library.openPlans(on: monday).map(\.workoutID) == [workout.id])
    }

    @Test func aPlanStaysWhenTheDayIsOver() throws {
        let workout = world.workout(["pull-up"]), today = day("2026-12-19")
        let item = try #require(world.library.plan(workout, on: today))
        #expect(!world.library.move(item, workout, to: day("2026-12-18")))
        #expect(!world.library.move(item, workout, to: today))
        #expect(world.library.openPlans(on: today).map(\.id) == [item.id])
    }

    @Test func movingOntoARestDayTakesItsPlace() throws {
        let workout = world.workout(["pull-up"]), tomorrow = day("2026-12-20")
        world.library.plan(nil, on: tomorrow)
        let item = try #require(world.library.plan(workout, on: day("2026-12-19")))
        #expect(world.library.move(item, workout, to: tomorrow))
        #expect(world.library.openPlans(on: tomorrow).map(\.isRest) == [false])
    }

    // MARK: Words

    @Test func aNewWorkoutIsNamedAfterItsMuscles() {
        func name(_ ids: [String], taken: [String] = []) -> String? { WorkoutName.suggested(for: ids.compactMap { catalog[$0] }, taken: taken) }
        #expect(name([]) == nil)
        #expect(name(["incline-db-press", "pull-up"]) == "Upper Body")
        #expect(name(["front-squat", "standing-calf-raise"]) == "Lower Body")
        #expect(name(["front-squat", "pull-up"]) == "Full Body")
        #expect(name(["incline-treadmill-walk"]) == "Cardio")
        // Cardio to warm up does not make it another kind of workout.
        #expect(name(["incline-treadmill-walk", "pull-up"]) == "Upper Body")
        #expect(name(["pull-up"], taken: ["upper body", "Upper Body 2"]) == "Upper Body 3")
    }

    @Test func aDayFurtherAwayIsNamedByItsDate() {
        let today = day("2026-12-19")
        #expect(Format.weekday(day("2026-12-25"), today: today) == "Friday")
        #expect(Format.weekday(day("2026-12-26"), today: today) == "Dec 26")
    }
}
