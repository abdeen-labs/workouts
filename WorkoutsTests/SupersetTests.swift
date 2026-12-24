// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

@Suite struct ExerciseListTests {
    @Test func aListIsWrittenAsNestedLists() throws {
        let list = ExerciseList(groups: [["a"], [], ["b", "c"]])
        #expect(list.ids == ["a", "b", "c"] && list.groups.count == 2)
        #expect(String(decoding: try JSONEncoder().encode(list), as: UTF8.self) == #"[["a"],["b","c"]]"#)
        #expect(try JSONDecoder().decode(ExerciseList.self, from: JSONEncoder().encode(list)) == list)
        #expect(list.filter { $0 != "b" } == ["a", "c"])
        #expect(list != ["a", "b", "c"])
    }

    @Test func exercisesAreJoinedAndSeparated() {
        var groups = [["a"], ["b"], ["c"]]
        groups.joinNext(1)
        #expect(groups == [["a"], ["b", "c"]])
        groups.joinNext(0)
        #expect(groups == [["a", "b", "c"]])
        groups.joinNext(0)
        #expect(groups == [["a", "b", "c"]])
        groups.separate(0, 1)
        #expect(groups == [["a", "c"], ["b"]])
        groups.separate(1, 0)
        #expect(groups == [["a", "c"], ["b"]])
        groups.remove(0, 0)
        groups.remove(1, 0)
        #expect(groups == [["c"]])
    }
}

/// Taking turns, and arranging supersets while training.
@MainActor @Suite struct SupersetTests {
    let world = World(at("2026-12-19", 18))
    let press = "incline-db-press", row = "kneeling-cable-row", curl = "pull-up"

    private func engine(_ groups: [[String]]) -> SessionEngine {
        world.start(world.library.saveWorkout(nil, name: "Upper", exercises: ExerciseList(groups: groups)))
    }

    private func enter(_ e: SessionEngine, _ weight: Double = 60, _ reps: Double = 10) {
        let exercise = e.current, row = e.openRow(of: exercise)!.id
        e.enter(.weight, weight, row: row, of: exercise)
        e.enter(.reps, reps, row: row, of: exercise)
        e.moveOn(after: row, of: exercise)
    }

    @Test func theRestComesAfterEachHadItsTurn() {
        let e = engine([[press, row], [curl]])
        #expect(e.partner?.exerciseID == row && e.next?.exerciseID == row)
        for round in 1...3 {
            enter(e)
            #expect(e.current.exerciseID == row && e.rest.phase(at: world.now) == .idle)
            enter(e)
            #expect(e.rest.phase(at: world.now) == .running)
            #expect(e.current.exerciseID == (round < 3 ? press : row))
        }
        // Nothing is left in it, so what follows is next.
        #expect(e.partner == nil && e.next?.exerciseID == curl)
    }

    @Test func oneWithFewerSetsIsLeftOut() {
        let e = engine([[press, row]])
        e.deleteRow(e.exercises[1].rows[2].id, of: e.exercises[1])
        for _ in 0..<4 { enter(e) }
        #expect(e.current.exerciseID == press)
        enter(e)
        #expect(e.rest.phase(at: world.now) == .running)
        #expect(e.exercises.map(\.workingSetCount) == [3, 2])
    }

    @Test func threeTakeTurnsFromWhereTheyAreStarted() {
        let e = engine([[press, row, curl]])
        e.show(e.exercises[1])
        enter(e)
        #expect(e.current.exerciseID == curl)
        enter(e, 0)
        #expect(e.current.exerciseID == press && e.rest.phase(at: world.now) == .idle)
        enter(e)
        #expect(e.rest.phase(at: world.now) == .running && e.current.exerciseID == press)
    }

    @Test func aWarmUpDoesNotPassTheTurnOn() {
        let e = engine([[press, row]])
        e.toggleWarmUp(row: e.current.rows[0].id, of: e.current)
        enter(e, 30)
        #expect(e.current.exerciseID == press && e.rest.phase(at: world.now) == .running)
        enter(e)
        #expect(e.current.exerciseID == row && e.rest.phase(at: world.now) == .idle)
    }

    @Test func theLogButtonPassesTheTurnOn() {
        let list = ExerciseList(groups: [[press, row]])
        world.log(world.library.saveWorkout(nil, name: "Upper", exercises: list), on: "2026-12-17", [[weighted(60, 10)], [weighted(90, 12)]])
        let e = engine(list.groups)
        #expect(e.logPlaceholder(row: e.current.rows[0].id, of: e.current))
        #expect(e.current.exerciseID == row)
    }

    @Test func theKeypadGoesAlongAndACorrectionStays() {
        let c = WorkoutController(engine: engine([[press, row]])), e = c.engine
        func type(_ field: SetField, _ row: UUID, _ exercise: SessionExercise, _ digits: Int...) {
            if c.target != .init(exercise: exercise.id, row: row, field: field) { c.open(field, row: row, of: exercise) }
            for digit in digits { c.press { $0.digit(digit) } }
            c.next()
        }
        let first = e.exercises[0], second = e.exercises[1]
        type(.weight, first.rows[0].id, first, 6, 0)
        #expect(!c.isLast)
        type(.reps, first.rows[0].id, first, 9)
        #expect(e.current.id == second.id && c.target == .init(exercise: second.id, row: second.rows[0].id, field: .weight))
        c.leave()
        #expect(c.target != nil)
        type(.weight, second.rows[0].id, second, 9, 0)
        type(.reps, second.rows[0].id, second, 8)
        #expect(e.current.id == first.id && c.target == .init(exercise: first.id, row: first.rows[1].id, field: .weight))
        c.close()
        type(.reps, first.rows[0].id, first, 1, 0)
        #expect(e.current.id == first.id && first.rows[0].values == weighted(60, 10))
        e.show(second)
        c.open(.weight, row: first.rows[2].id, of: first)
        c.leave()
        #expect(c.target == nil)
    }

    @Test func exercisesAreArrangedWhileTraining() throws {
        let e = engine([[press], [row], [curl]])
        e.joinNext(0)
        #expect(e.currentList == ExerciseList(groups: [[press, row], [curl]]))
        e.move(from: 0, to: 1)
        #expect(e.currentList == ExerciseList(groups: [[curl], [press, row]]))
        e.separate(e.exercises[1])
        #expect(e.currentList == [curl, row, press] && e.exercises.allSatisfy { $0.superset == nil })
        e.joinNext(1)
        e.remove(e.exercises[2])
        #expect(e.currentList == [curl, row] && e.exercises.allSatisfy { $0.superset == nil })
        e.add([catalog["high-plank"]!, catalog["front-squat"]!], asSuperset: true)
        #expect(e.currentList == ExerciseList(groups: [[curl], [row], ["high-plank", "front-squat"]]))
        let again = try #require(world.relaunch())
        #expect(again.currentList == e.currentList)
    }

    @Test func aReplacementTakesTheTurnsOver() {
        let e = engine([[press, row]])
        enter(e)
        e.show(e.exercises[0])
        e.swap(e.exercises[0], for: catalog["bench-press"]!)
        #expect(e.currentList == ExerciseList(groups: [["bench-press", row]]))
        #expect(e.partner?.exerciseID == row)
        // What is left of the superset is the one exercise and the sets of the one it replaced.
        e.remove(e.exercises[2])
        #expect(e.exercises.allSatisfy { $0.superset == nil })
    }

    @Test func theLogAndTheWorkoutKeepIt() throws {
        let e = engine([[press], [row]])
        e.joinNext(0)
        enter(e)
        enter(e)
        let ending = try #require(e.end())
        #expect(ending.logged.exercises.supersets(\.superset).map(\.count) == [2])
        #expect(ending.listBefore == [press, row] && ending.listAfter == ExerciseList(groups: [[press, row]]))
        #expect(world.library.workouts[0].exercises == ending.listAfter)
    }
}
