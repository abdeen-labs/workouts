// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import SwiftData
import Testing
@testable import Workouts

@MainActor @Suite struct SessionTests {
    let world = World(at("2026-12-19", 18))
    let ids = ["incline-db-press", "pull-up", "high-plank"]

    func engine(_ ids: [String]? = nil) -> SessionEngine { world.start(world.workout(ids ?? self.ids)) }

    @Test func greyNumbersAreNeverSaved() throws {
        let workout = world.workout(ids)
        world.log(workout, on: "2026-12-17", [[weighted(60, 10), weighted(60, 9), weighted(55, 8)], [weighted(nil, 8)], [SetValues(seconds: 50)]])
        let engine = world.start(workout)
        #expect(engine.placeholders(for: engine.current) == [weighted(60, 10), weighted(60, 9), weighted(55, 8)])
        #expect(engine.exercises.flatMap(\.rows).allSatisfy { $0.values.isEmpty })
        #expect(engine.enteredSetCount == 0 && engine.emptyExerciseCount == 3)

        engine.enter(.weight, 60, row: engine.current.rows[0].id, of: engine.current)
        engine.enter(.reps, 10, row: engine.current.rows[0].id, of: engine.current)
        let ending = try #require(engine.end())
        #expect(ending.logged.exercises.count == 1)
        #expect(ending.logged.exercises[0].sets.map(\.values) == [weighted(60, 10)])
        let json = String(decoding: try world.library.export().data(), as: UTF8.self)
        #expect(json.components(separatedBy: "\"enteredAt\"").count - 1 == 6)
    }

    @Test func pullUpsCountTheBodyWeightOnlyOnceItIsRead() async throws {
        world.units = kg
        _ = world.log(world.workout(["pull-up"]), on: "2026-12-17", [[weighted(nil, 10, .kg), weighted(20, 5, .kg)]])
        let app = world.app { [BodyMass(kg: 81, day: day("2026-12-18")), BodyMass(kg: 80, day: day("2026-12-16"))] }
        func lifted() -> Double { WeekTotals(history: app.library.history, week: day("2026-12-17").week()).kg }
        await app.syncBodyWeight()
        #expect(lifted() == 20 * 5)
        app.settings.readsBodyWeight = true
        await app.syncBodyWeight()
        #expect(lifted() == 80 * 10 + 100 * 5)
        app.settings.readsBodyWeight = false
        await app.syncBodyWeight()
        #expect(lifted() == 20 * 5)
    }

    @Test func halfASetIsDroppedAtTheEnd() throws {
        let engine = engine(["incline-db-press"])
        let rows = engine.current.rows
        engine.enter(.weight, 60, row: rows[0].id, of: engine.current)
        engine.enter(.reps, 10, row: rows[0].id, of: engine.current)
        engine.enter(.weight, 70, row: rows[1].id, of: engine.current)
        #expect(engine.enteredSetCount == 1)
        let ending1 = try #require(engine.end())
        #expect(ending1.logged.setCount == 1)
    }

    @Test func endingWithNothingLeavesNoTrace() {
        let engine = engine()
        #expect(engine.end() == nil)
        #expect(world.library.active == nil && world.library.history.sessions.isEmpty)
        #expect(world.library.dayLog.status(day("2026-12-19")) == .none)
    }

    @Test func discardThrowsItAllAway() throws {
        let engine = engine()
        engine.enter(.reps, 5, row: engine.exercises[1].rows[0].id, of: engine.exercises[1])
        engine.discard()
        #expect(world.library.history.sessions.isEmpty && world.library.active == nil)
        let left = try world.container.mainContext.fetchCount(FetchDescriptor<SessionExercise>())
        #expect(left == 0)
    }

    @Test func restStartsOnceWhenASetStartsToCount() {
        let engine = engine()
        let row = engine.current.rows[0].id
        engine.enter(.weight, 60, row: row, of: engine.current)
        #expect(engine.rest.phase(at: world.now) == .idle)
        engine.enter(.reps, 10, row: row, of: engine.current)
        #expect(engine.rest.phase(at: world.now) == .running && engine.rest.length == 120)
        world.advance(60)
        engine.enter(.reps, 11, row: row, of: engine.current)
        #expect(engine.rest.remaining(at: world.now) == 60)
    }

    @Test func restLengthIsRememberedPerExercise() {
        let engine = engine()
        engine.adjustRest(by: 15)
        #expect(engine.rest.length == 135)
        engine.show(engine.exercises[1])
        #expect(engine.rest.length == 120)
        engine.show(engine.exercises[0])
        #expect(engine.rest.length == 135)
        #expect(world.library.restLength(for: "incline-db-press") == 135)
    }

    @Test func adjustingWhileRestingChangesTheExerciseRestedFrom() {
        let engine = engine()
        let press = engine.current
        engine.enter(.weight, 60, row: press.rows[0].id, of: press)
        engine.enter(.reps, 10, row: press.rows[0].id, of: press)
        engine.show(engine.exercises[1])
        world.advance(30)
        engine.adjustRest(by: 15)
        #expect(engine.rest.remaining(at: world.now) == 105)
        #expect(world.library.restLength(for: "incline-db-press") == 135 && world.library.restLength(for: "pull-up") == 120)
    }

    @Test func relaunchRestoresEverything() throws {
        let engine = engine()
        let press = engine.current
        engine.enter(.weight, 60, row: press.rows[0].id, of: press)
        engine.enter(.reps, 10, row: press.rows[0].id, of: press)
        engine.addRow(to: press)
        engine.deleteRow(press.rows[1].id, of: press)
        engine.show(engine.exercises[2])
        world.advance(48)
        let rows = engine.exercises.map(\.rows), rest = engine.rest

        let back = try #require(world.relaunch())
        #expect(back.exercises.map(\.rows) == rows)
        #expect(back.rest == rest && back.rest.remaining(at: world.now) == 72)
        #expect(back.currentIndex == 2)
        #expect(back.session.startedAt == at("2026-12-19", 18))
    }

    @Test func aClockSurvivesARelaunchAndStopEntersTheTime() throws {
        let engine = engine(["high-plank"])
        engine.startClock(row: engine.current.rows[0].id, of: engine.current)
        #expect(engine.enteredSetCount == 0)
        world.advance(32)
        let back = try #require(world.relaunch())
        let running = try #require(back.runningClock)
        back.stopClock(row: running.row.id, of: running.exercise)
        #expect(back.current.rows[0].values == SetValues(seconds: 32))
        #expect(back.runningClock == nil && back.rest.phase(at: world.now) == .running)
    }

    @Test func aClockThatWasNeverStoppedIsNotLogged() throws {
        let engine = engine(["high-plank", "pull-up"])
        engine.enter(.reps, 8, row: engine.exercises[1].rows[0].id, of: engine.exercises[1])
        engine.startClock(row: engine.exercises[0].rows[0].id, of: engine.exercises[0])
        world.advance(60)
        let ending2 = try #require(engine.end())
        #expect(ending2.logged.exercises.map(\.exerciseID) == ["pull-up"])
    }

    @Test func startingAClockEntersTheOneBeforeIt() {
        let engine = engine(["incline-treadmill-walk"])
        let rows = engine.current.rows
        engine.startClock(row: rows[0].id, of: engine.current)
        world.advance(600)
        engine.startClock(row: rows[1].id, of: engine.current)
        #expect(engine.current.rows[0].values.seconds == 600)
        #expect(engine.runningClock?.row.id == rows[1].id)
        #expect(engine.rest.phase(at: world.now) == .idle)
    }

    @Test func logButtonEntersLastTimeOnceAndOnlyWhenItWouldCount() {
        let workout = world.workout(ids)
        world.log(workout, on: "2026-12-17", [[weighted(60, 10), weighted(60, 9)], [weighted(nil, 8)], [SetValues(seconds: 50)]])
        let engine = world.start(workout)
        let row = engine.current.rows[1].id
        #expect(engine.logPlaceholder(row: row, of: engine.current))
        #expect(!engine.logPlaceholder(row: row, of: engine.current))
        #expect(engine.current.rows[1].values == weighted(60, 9))
        #expect(engine.rest.phase(at: world.now) == .running)
        engine.addRow(to: engine.current)
        #expect(!engine.logPlaceholder(row: engine.current.rows[2].id, of: engine.current))
    }

    @Test func zeroIsNothingExceptForWeight() {
        let engine = engine()
        let row = engine.current.rows[0].id
        engine.enter(.weight, 0, row: row, of: engine.current)
        engine.enter(.reps, 0, row: row, of: engine.current)
        #expect(engine.current.rows[0].values == weighted(0, nil))
    }

    @Test func numbersKeepTheUnitTheyWereEnteredIn() throws {
        let workout = world.workout(["front-squat"])
        world.log(workout, on: "2026-12-10", [[weighted(135, 5)]])
        world.units = kg
        let engine = world.start(workout)
        #expect(engine.placeholders(for: engine.current)[0].weight == 61)
        engine.enter(.weight, 60, row: engine.current.rows[0].id, of: engine.current)
        engine.enter(.reps, 5, row: engine.current.rows[0].id, of: engine.current)
        _ = engine.end()
        let sets = world.library.history.entries(for: "front-squat").map { $0.exercise.sets[0].values }
        #expect(sets == [weighted(135, 5, .lb), weighted(60, 5, .kg)])
    }

    @Test func swappingReplacesAndKeepsWhatWasEntered() throws {
        let engine = engine()
        engine.swap(engine.current, for: catalog["incline-bench-press"]!)
        #expect(engine.exercises.map(\.exerciseID) == ["incline-bench-press", "pull-up", "high-plank"])
        #expect(engine.currentIndex == 0)

        engine.enter(.weight, 100, row: engine.current.rows[0].id, of: engine.current)
        engine.enter(.reps, 5, row: engine.current.rows[0].id, of: engine.current)
        engine.swap(engine.current, for: catalog["db-bench-press"]!)
        #expect(engine.exercises.map(\.exerciseID) == ["incline-bench-press", "db-bench-press", "pull-up", "high-plank"])
        #expect(engine.currentList == ["db-bench-press", "pull-up", "high-plank"])
        #expect(engine.exercises[0].rows.count == 1 && engine.currentIndex == 1)
    }

    @Test func changesAreKeptInTheWorkoutAndCanBeUndone() throws {
        let workout = world.workout(ids)
        let engine = world.start(workout)
        engine.enter(.reps, 8, row: engine.exercises[1].rows[0].id, of: engine.exercises[1])
        engine.move(from: 2, to: 0)
        engine.add([catalog["front-squat"]!])
        engine.remove(engine.exercises.first { $0.exerciseID == "incline-db-press" }!)
        let ending = try #require(engine.end())
        #expect(ending.listBefore == ExerciseList(ids))
        #expect(workout.exerciseIDs == ["high-plank", "pull-up", "front-squat"])
        world.library.saveWorkout(workout, name: workout.name, exercises: try #require(ending.listBefore))
        #expect(workout.exerciseIDs == ids)
    }

    @Test func anUnchangedSessionOffersNothingToKeep() throws {
        let engine = engine()
        engine.enter(.reps, 8, row: engine.exercises[1].rows[0].id, of: engine.exercises[1])
        let ending3 = try #require(engine.end())
        #expect(ending3.listBefore == nil)
    }

    @Test func aSessionBelongsToTheDayItStartedOn() throws {
        world.now = at("2026-12-18", 23, 50)
        let engine = engine(["pull-up"])
        world.now = at("2026-12-19", 0, 20)
        engine.enter(.reps, 8, row: engine.current.rows[0].id, of: engine.current)
        let ending4 = try #require(engine.end())
        #expect(ending4.logged.day == day("2026-12-18"))
        #expect(world.library.dayLog.currentStreak() == 1)
    }

    @Test func greyRowsSkipSessionsWhereNothingWasEntered() {
        let workout = world.workout(["incline-db-press", "pull-up"])
        world.log(workout, on: "2026-12-14", [[weighted(60, 10), weighted(60, 9)], [weighted(nil, 8)]])
        world.log(workout, on: "2026-12-16", [[], [weighted(nil, 9)]])
        let engine = world.start(workout)
        #expect(engine.exercises[0].rows.count == 2 && engine.placeholders(for: engine.exercises[0])[0] == weighted(60, 10))
        #expect(engine.exercises[1].rows.count == 1)
    }
}

@MainActor @Suite struct PlanTests {
    let world = World(at("2026-12-19", 12))

    @Test func thePastCannotBePlanned() {
        let workout = world.workout(["pull-up"])
        #expect(world.library.plan(nil, on: day("2026-12-18")) == nil)
        #expect(world.library.plan(workout, on: day("2026-12-18")) == nil)
        #expect(world.library.plan(workout, on: day("2026-12-19")) != nil)
        #expect(world.library.plan(nil, on: day("2026-12-20")) != nil)
    }

    @Test func aPlanFreezesAtMidnight() throws {
        let workout = world.workout("Upper Body", ["pull-up"])
        let item = try #require(world.library.plan(workout, on: day("2026-12-19")))
        world.now = at("2026-12-20", 0, 1)
        #expect(!world.library.remove(item))
        #expect(!world.library.replace(item, with: nil))
        #expect(SessionEngine.start(workout, plan: item, library: world.library, units: lb) == nil)
        world.library.saveWorkout(workout, name: "Renamed", exercises: ["pull-up", "front-squat"])
        #expect(item.name == "Upper Body" && item.exerciseIDs == ["pull-up"])
        #expect(world.library.dayLog.status(day("2026-12-19")) == .missed)
    }

    @Test func openDaysFollowTheWorkout() throws {
        let workout = world.workout("Upper Body", ["pull-up"])
        let item = try #require(world.library.plan(workout, on: day("2026-12-21")))
        world.library.saveWorkout(workout, name: "Pull", exercises: ["pull-up", "front-squat"])
        #expect(item.name == "Pull" && item.exerciseIDs.count == 2)
        world.library.delete(workout)
        #expect(world.library.openPlans(on: day("2026-12-21")).isEmpty)
    }

    @Test func aDayHoldsSeveralWorkouts() throws {
        let today = day("2026-12-19"), push = world.workout("Push", ["pull-up"]), run = world.workout("Legs", ["front-squat"])
        let first = try #require(world.library.plan(push, on: today))
        let second = try #require(world.library.plan(run, on: today))
        for (workout, item) in [(push, first), (run, second)] {
            let engine = world.start(workout, plan: item), row = engine.current.rows[0].id
            engine.enter(.weight, 20, row: row, of: engine.current)
            engine.enter(.reps, 8, row: row, of: engine.current)
            _ = engine.end()
        }
        #expect(world.library.history.sessions(on: today).map(\.name) == ["Push", "Legs"])
        #expect(world.library.openPlans(on: today).isEmpty)
        #expect(world.library.plan(push, on: today) != nil)
    }

    @Test func theFigureShowsWhereTheWorkIs() {
        func crop(_ ids: [String], closeUp: Bool = true) -> BodyMap.Crop { BodyMap.crop(MuscleLight.intensities(for: ids.map { catalog[$0]! }), closeUp: closeUp) }
        #expect(crop(["incline-db-press", "pull-up"]) == .upper)
        #expect(crop(["front-squat", "standing-calf-raise"]) == .lower)
        #expect(crop(["front-squat", "standing-calf-raise"], closeUp: false) == .whole)
        #expect(crop(["front-squat", "bench-press"]) == .whole)
        #expect(crop([]) == .upper)
    }

    @Test func aWorkoutSaysWhenItIsPlannedOrWasDone() {
        let workout = world.workout(["pull-up"])
        #expect(world.library.status(of: workout) == nil)
        world.log(workout, on: "2026-12-18", [[weighted(nil, 5)]])
        #expect(world.library.status(of: workout) == "Last done yesterday")
        world.library.plan(workout, on: day("2026-12-20"))
        #expect(world.library.status(of: workout) == "Planned for tomorrow")
    }

    @Test func deletingAWorkoutKeepsWhatWasLogged() {
        let workout = world.workout(["pull-up"])
        world.log(workout, on: "2026-12-18", [[weighted(nil, 5)]])
        world.library.delete(workout)
        #expect(world.library.workouts.isEmpty)
        #expect(world.library.history.sessions(on: day("2026-12-18")).count == 1)
    }

    @Test func aWorkoutAndARestDayDoNotShareADay() {
        let workout = world.workout(["pull-up"])
        world.library.plan(nil, on: day("2026-12-20"))
        world.library.plan(workout, on: day("2026-12-20"))
        #expect(world.library.openPlans(on: day("2026-12-20")).map(\.isRest) == [false])
        #expect(world.library.plan(nil, on: day("2026-12-20")) == nil)
        world.library.plan(workout, on: day("2026-12-20"))
        #expect(world.library.openPlans(on: day("2026-12-20")).count == 2)
    }

    @Test func startingUsesUpThePlan() throws {
        let workout = world.workout(["pull-up"])
        let item = try #require(world.library.plan(workout, on: day("2026-12-19")))
        let engine = world.start(workout, plan: item)
        #expect(world.library.openPlans(on: day("2026-12-19")).isEmpty)
        engine.enter(.reps, 8, row: engine.current.rows[0].id, of: engine.current)
        _ = engine.end()
        #expect(world.library.dayLog.status(day("2026-12-19")) == .done)
        #expect(!world.library.remove(item))
    }

    @Test func discardingGivesThePlanBack() throws {
        let workout = world.workout(["pull-up"])
        let item = try #require(world.library.plan(workout, on: day("2026-12-19")))
        world.start(workout, plan: item).discard()
        #expect(world.library.openPlans(on: day("2026-12-19")).map(\.id) == [item.id])
    }

    @Test func workoutsAreOfferedLeastRecentFirst() {
        let a = world.workout("A", ["pull-up"]), b = world.workout("B", ["pull-up"])
        _ = world.workout("C", ["pull-up"])
        world.log(a, on: "2026-12-18", [[weighted(nil, 5)]])
        world.log(b, on: "2026-12-06", [[weighted(nil, 5)]])
        #expect(world.library.workoutsByLastDone.map(\.name) == ["C", "B", "A"])
    }
}

@MainActor @Suite struct CorrectionTests {
    let world = World(at("2026-12-19", 12))

    @Test func onlyTheValueOfAnEnteredNumberChanges() {
        let done = world.log(world.workout(["front-squat"]), on: "2026-12-10", [[weighted(135, 5)]])
        let exercise = done.exercises[0], row = exercise.sets[0]
        world.units = kg
        func correct(_ field: SetField, _ value: Double) -> Bool {
            world.library.correct(session: done.id, exercise: exercise.id, row: row.id, [field: value])
        }
        #expect(correct(.weight, 140))
        #expect(correct(.reps, 6))
        let now = world.library.history[done.id]!
        #expect(now.exercises[0].sets.map(\.values) == [weighted(140, 6, .lb)])
        #expect(now.day == done.day && now.start == done.start && now.end == done.end)
        #expect(!correct(.reps, 0))
        #expect(!correct(.time, 30))
        #expect(world.library.history[done.id]!.setCount == 1)
    }

    @Test func aRunningSessionIsNotCorrected() {
        let engine = world.start(world.workout(["pull-up"]))
        engine.enter(.reps, 8, row: engine.current.rows[0].id, of: engine.current)
        #expect(!world.library.correct(session: engine.session.id, exercise: engine.current.id, row: engine.current.rows[0].id, [.reps: 9]))
    }

    @Test func aLoggedWorkoutCanBeDeleted() throws {
        let workout = world.workout(["pull-up"]), library = world.library!
        let plan = try #require(library.plan(workout, on: day("2026-12-19")))
        let older = world.log(workout, on: "2026-12-17", [[weighted(nil, 8)]])
        let engine = world.start(workout, plan: plan)
        engine.enter(.reps, 9, row: engine.current.rows[0].id, of: engine.current)
        #expect(!library.delete(session: engine.session.id), "it is still running")
        let done = try #require(engine.end()).logged
        #expect(library.history.lastSets(for: "pull-up").map(\.values.reps) == [9])
        #expect(library.delete(session: done.id) && !library.delete(session: done.id))
        #expect(library.history.sessions.map(\.id) == [older.id] && library.history.lastSets(for: "pull-up").map(\.values.reps) == [8])
        #expect(library.openPlans(on: day("2026-12-19")).map(\.id) == [plan.id], "today it can be done again")
        #expect(library.workouts.count == 1)
        #expect(try library.context.fetchCount(FetchDescriptor<SessionExercise>()) == 1)
    }

    @Test func deletingAWorkoutOfAPastDayTakesItsPlanAlong() throws {
        let workout = world.workout(["pull-up"]), library = world.library!
        let plan = try #require(library.plan(workout, on: day("2026-12-19")))
        let engine = world.start(workout, plan: plan)
        engine.enter(.reps, 9, row: engine.current.rows[0].id, of: engine.current)
        let done = try #require(engine.end()).logged
        world.advance(2 * 86_400)
        #expect(library.delete(session: done.id))
        #expect(library.openPlans(on: day("2026-12-19")).isEmpty && library.history.sessions.isEmpty)
    }
}
