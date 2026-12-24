// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// Warm-ups are logged and shown, and count for nothing else.
@MainActor @Suite struct WarmUpTests {
    let world = World(at("2026-12-19", 18))
    let press = "incline-db-press"

    @Test func aWarmUpComesOnTopOfTheSets() {
        let e = world.start(world.workout([press])), exercise = e.current
        let first = exercise.rows[0].id
        e.toggleWarmUp(row: first, of: exercise)
        #expect(exercise.rows.numbers == [nil, 1, 2, 3])
        e.toggleWarmUp(row: first, of: exercise)
        #expect(exercise.rows.numbers == [1, 2, 3] && exercise.rows[0].id == first)
    }

    @Test func lastTimesNumbersStayWithTheSets() {
        world.log(world.workout([press]), on: "2026-12-17", [[weighted(60, 10), weighted(60, 9), weighted(55, 8)]])
        let e = world.start(world.library.workouts[0]), exercise = e.current
        e.toggleWarmUp(row: exercise.rows[0].id, of: exercise)
        #expect(e.placeholders(for: exercise) == [SetValues(), weighted(60, 10), weighted(60, 9), weighted(55, 8)])
        // Its weight is its own.
        e.enter(.weight, 30, row: exercise.rows[0].id, of: exercise)
        e.enter(.reps, 12, row: exercise.rows[0].id, of: exercise)
        #expect(e.placeholders(for: exercise).dropFirst().map(\.weight) == [60, 60, 55])
        e.enter(.weight, 65, row: exercise.rows[1].id, of: exercise)
        #expect(e.placeholders(for: exercise).map(\.weight) == [nil, 60, 65, 65])
    }

    @Test func aRowWithNumbersStaysWhenAnotherBecomesASet() {
        let e = world.start(world.workout([press])), exercise = e.current
        e.toggleWarmUp(row: exercise.rows[0].id, of: exercise)
        for row in exercise.rows {
            e.enter(.weight, 40, row: row.id, of: exercise)
            e.enter(.reps, 10, row: row.id, of: exercise)
        }
        e.toggleWarmUp(row: exercise.rows[0].id, of: exercise)
        #expect(exercise.rows.numbers == [1, 2, 3, 4] && exercise.workingSetCount == 4)
    }

    @Test func itComesBackNextTimeAndCountsForNothing() throws {
        let workout = world.workout([press]), e = world.start(workout), exercise = e.current
        e.toggleWarmUp(row: exercise.rows[0].id, of: exercise)
        // Heavier than the set, so it would be the best one.
        for (i, values) in [weighted(100, 12), weighted(60, 10)].enumerated() {
            e.enter(.weight, values.weight, row: exercise.rows[i].id, of: exercise)
            e.enter(.reps, values.reps.map(Double.init), row: exercise.rows[i].id, of: exercise)
        }
        let logged = try #require(e.end()).logged, history = world.library.history
        #expect(logged.exercises[0].sets.count == 2 && logged.setCount == 1)
        #expect(WeightUnit.lb.fromKg(Volume.kg(logged)).rounded() == 1200)
        #expect(history.best(for: press)?.values == weighted(60, 10))
        #expect(MuscleSets.count([logged], catalog: catalog)[.chest] == 1)
        let next = world.start(workout)
        #expect(next.current.rows.map(\.isWarmUp) == [true, false])
        #expect(next.placeholders(for: next.current) == [weighted(100, 12), weighted(60, 10)])
    }

    @Test func anExerciseWithNothingButAWarmUpIsLoggedAndHasNoBest() throws {
        let e = world.start(world.workout([press])), exercise = e.current
        e.toggleWarmUp(row: exercise.rows[0].id, of: exercise)
        e.enter(.weight, 30, row: exercise.rows[0].id, of: exercise)
        e.enter(.reps, 10, row: exercise.rows[0].id, of: exercise)
        #expect(try #require(e.end()).logged.exercises.count == 1)
        #expect(world.library.history.recentExerciseIDs.isEmpty && world.library.history.best(for: press) == nil)
    }

    @Test func theNextRowIsNoWarmUpOnceTheSetsHaveBegun() {
        let e = world.start(world.workout([press])), exercise = e.current
        e.toggleWarmUp(row: exercise.rows[0].id, of: exercise)
        #expect(e.openRow(of: exercise)?.id == exercise.rows[0].id)
        #expect(WorkoutAttributes.ContentState(e).position == "Warm-up")
        e.enter(.weight, 60, row: exercise.rows[1].id, of: exercise)
        e.enter(.reps, 10, row: exercise.rows[1].id, of: exercise)
        #expect(e.openRow(of: exercise)?.id == exercise.rows[2].id)
        #expect(WorkoutAttributes.ContentState(e).position == "Set 2 of 3")
    }

    @Test func cardioHasNone() {
        let e = world.start(world.workout(["incline-treadmill-walk"]))
        e.toggleWarmUp(row: e.current.rows[0].id, of: e.current)
        #expect(e.current.rows.allSatisfy { !$0.isWarmUp })
    }
}

@Suite struct MuscleSetTests {
    @Test func aSetCountsForWhatItWorksAndHalfForWhatHelps() {
        let bench = catalog["bench-press"]!
        let sets = MuscleSets.count([session("2026-12-18", [logged("bench-press", [weighted(100, 5), weighted(100, 5)])])], catalog: catalog)
        #expect(sets[.chest] == 2 && sets[.triceps] == 1)
        #expect(bench.secondaryMuscles.contains { MuscleGroup(slug: $0) == .triceps })
        #expect(MuscleSets.count([session("2026-12-18", [logged("incline-treadmill-walk", [SetValues(seconds: 600)])])], catalog: catalog).isEmpty)
    }

    @Test func weeksEndWithThisOne() {
        let history = History([session("2026-12-18", [logged("bench-press", [weighted(100, 5)])]), session("2026-12-08", [logged("bench-press", [weighted(100, 5), weighted(100, 5)])])])
        let weeks = MuscleSets.weeks(3, history: history, catalog: catalog, today: day("2026-12-19"))
        #expect(weeks.map { $0[.chest] ?? 0 } == [0, 2, 1])
    }

    @Test func everyMuscleIsReadBackFromItsSlugs() {
        for muscle in MuscleGroup.allCases { #expect(muscle.slugs.allSatisfy { MuscleGroup(slug: $0) == muscle }, "\(muscle)") }
        #expect(MuscleSets.light([.chest: 20, .triceps: 5])["pectoralis_major"] == 1)
        #expect(MuscleSets.light([.triceps: 5])["triceps_brachii"] == 0.5)
    }

    @Test func aSingleIsItsOwnMax() {
        #expect(Headline.estimatedMax(weighted(100, 1, .kg)) == 100)
        #expect(Headline.estimatedMax(weighted(100, 30, .kg)) == 200)
    }
}
