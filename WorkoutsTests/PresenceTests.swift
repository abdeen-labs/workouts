// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// What the Lock Screen is told, and what its buttons do.
@MainActor @Suite struct PresenceTests {
    let world = World(at("2026-12-19", 18))
    typealias State = WorkoutAttributes.ContentState

    private func engine(_ ids: [String], last: [[SetValues]]) -> SessionEngine {
        let workout = world.workout(ids)
        world.log(workout, on: "2026-12-17", last)
        return world.start(workout)
    }

    @Test func showsTheNextSetAndCountsTheRest() {
        let e = engine(["incline-db-press"], last: [[weighted(60, 10), weighted(60, 9), weighted(55, 8)]])
        #expect(State(e).position == "Set 1 of 3" && State(e).timer == .workout)
        e.logPlaceholder(row: e.current.rows[0].id, of: e.current)
        let state = State(e)
        #expect(state.exercise == "Incline Dumbbell Press" && state.position == "Set 2 of 3" && state.lastTime == "60 × 9")
        #expect(state.loggable == .init(row: e.current.rows[1].id, values: "60 × 9"))
        #expect(state.timer == .rest(start: world.now, end: world.now + 120))
        world.advance(48)
        e.pauseRest()
        #expect(State(e).timer == .paused(remaining: 72, fraction: 0.6))
        e.clearRest()
        #expect(State(e).timer == .workout)
    }

    @Test func logButtonEntersTheGreyNumbersOnce() {
        let e = engine(["incline-db-press"], last: [[weighted(60, 10), weighted(60, 9)]])
        let row = e.current.rows[0].id
        #expect(e.logPlaceholder(row: row, of: e.current))
        #expect(!e.logPlaceholder(row: row, of: e.current))
        #expect(e.enteredSetCount == 1 && e.rest.phase(at: world.now) == .running)
    }

    @Test func logButtonIsOnlyForWeightedAndBodyweightWithAGreyValue() {
        let e = engine(["pull-up", "high-plank"], last: [[SetValues(reps: 8)], [SetValues(seconds: 50)]])
        #expect(State(e).loggable?.values == "8")
        e.show(e.exercises[1])
        #expect(State(e).loggable == nil && State(e).lastTime == "0:50")
        e.startClock(row: e.current.rows[0].id, of: e.current)
        #expect(State(e).timer == .clock(world.now))

        let new = World(at("2026-12-19", 18))
        let first = new.start(new.workout(["incline-db-press"]))
        #expect(State(first).loggable == nil && State(first).lastTime == nil)
    }

    @Test func halfEnteredSetHasNoLogButton() {
        let e = engine(["incline-db-press"], last: [[weighted(60, 10)]])
        e.enter(.weight, 65, row: e.current.rows[0].id, of: e.current)
        #expect(State(e).loggable == nil && State(e).position == "Set 1 of 1")
    }

    @Test func buttonsReachTheRunningWorkout() async throws {
        let app = AppModel(container: world.container, catalog: catalog, defaults: UserDefaults(suiteName: "tests")!, now: { world.now })
        let workout = app.library.saveWorkout(nil, name: "Upper", exerciseIDs: ["pull-up"])
        app.library.plan(workout, on: app.today)
        app.start(try #require(app.library.openPlans(on: app.today).first))
        app.answerLiveActivity()
        let engine = try #require(app.engine), row = engine.current.rows[0].id
        engine.enter(.reps, 5, row: row, of: engine.current)
        #expect(engine.rest.phase(at: world.now) == .running)
        _ = try await SkipRestIntent().perform()
        #expect(engine.rest.phase(at: world.now) == .idle)
        _ = try await LogSetIntent(row: UUID()).perform()
        #expect(engine.enteredSetCount == 1)
    }
}
