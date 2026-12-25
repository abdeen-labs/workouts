// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// Exercises the user made.
@MainActor @Suite struct OwnExerciseTests {
    let world = World(at("2026-12-19", 18))
    var library: Library { world.library }

    private func belt() -> CustomExercise {
        CustomExercise(name: "  Belt Squat ", kind: .weighted, equipment: "machine", primary: [.quads], secondary: [.glutes])
    }

    @Test func itIsAnExerciseLikeAnyOther() throws {
        let saved = library.saveExercise(belt()), exercise = try #require(library.catalog[saved.id])
        #expect(exercise.name == "Belt Squat" && exercise.isOwn && exercise.fields == [.reps, .weight])
        #expect(library.catalog.named("belt squat")?.id == saved.id)
        #expect(library.catalog.search("belt").contains { $0.id == saved.id })
        #expect(library.catalog.swaps(for: exercise, excluding: []).contains { $0.primaryMuscles.contains("quadriceps") })
        #expect(library.isTaken(exerciseName: "Belt squat") && !library.isTaken(exerciseName: "Belt squat", except: saved.id))
        world.log(world.workout([saved.id]), on: "2026-12-18", [[weighted(200, 8)]])
        #expect(library.history.best(for: saved.id)?.values == weighted(200, 8))
        #expect(MuscleSets.count(library.history.sessions, catalog: library.catalog) == [.quads: 1, .glutes: 0.5])
        _ = world.relaunch()
        #expect(world.library.catalog[saved.id]?.name == "Belt Squat")
    }

    @Test func itCanBeChanged() {
        var details = belt()
        let saved = library.saveExercise(details)
        details.name = "Hip Belt Squat"
        details.kind = .repsOnly
        library.saveExercise(details)
        #expect(library.ownExercises.map(\.name) == ["Hip Belt Squat"])
        #expect(library.catalog[saved.id]?.fields == [.reps])
    }

    @Test func deletingTakesItOutOfWorkoutsAndKeepsTheLog() {
        let logged = library.saveExercise(belt()), unused = library.saveExercise(CustomExercise(name: "Jefferson Curl"))
        let both = library.saveWorkout(nil, name: "Legs", exercises: ExerciseList(groups: [["front-squat", logged.id], [unused.id]]))
        let alone = library.saveWorkout(nil, name: "Curls", exercises: [unused.id])
        world.log(world.workout([logged.id]), on: "2026-12-18", [[weighted(200, 8)]])
        library.deleteExercise(unused.id)
        #expect(library.catalog[unused.id] == nil && library.workout(alone.id) == nil)
        library.deleteExercise(logged.id)
        #expect(both.exercises == ["front-squat"])
        #expect(library.ownExercises.isEmpty && library.catalog[logged.id]?.name == "Belt Squat")
        #expect(!library.catalog.exercises.contains { $0.id == logged.id } && library.catalog.named("Belt Squat") == nil)
        #expect(!library.isTaken(exerciseName: "Belt Squat"))
        #expect(library.history.best(for: logged.id) != nil)
    }

    @Test func theCoachAddsOne() throws {
        let actions = CoachActions(library: library, units: lb, history: library.history, start: { _ in false })
        func add(_ name: String, _ logged: String = "weight and reps", _ muscles: [String] = ["quads"], _ equipment: String = "machine") -> CoachActions.Result {
            actions.perform(.createExercise(name: name, logged: logged, muscles: muscles, helping: ["Glutes"], equipment: equipment, isPerSide: false), earlier: [])
        }
        #expect(add("Barbell Bench Press").reply.contains("already has"))
        #expect(add("Belt Squat", "by feel").reply.contains("is not a way to log it"))
        #expect(add("Belt Squat", "reps", ["wings"]).reply.contains("no muscle called “wings”"))
        #expect(add("Belt Squat", "reps", ["quads"], "anvil").reply.contains("no equipment called “anvil”"))
        let result = add("Belt Squat"), change = try #require(result.change)
        #expect(library.ownExercises.first?.primary == [.quads] && library.ownExercises.first?.secondary == [.glutes])
        #expect(CoachActions.canUndo(change, in: library))
        let workout = library.saveWorkout(nil, name: "Legs", exercises: ExerciseList([library.ownExercises[0].id]))
        #expect(!CoachActions.canUndo(change, in: library))
        library.delete(workout)
        #expect(CoachActions.undo(change, in: library) && library.ownExercises.isEmpty)
    }

    @Test func theCoachWritesSupersets() throws {
        let actions = CoachActions(library: library, units: lb, history: library.history, start: { _ in false })
        let names = ["front-squat", "pull-up", "bench-press"].map { catalog[$0]!.name }
        let result = actions.perform(.createWorkout(name: "Full", exercises: [names[0], "\(names[1]) + \(names[2])"]), earlier: [])
        #expect(library.workouts.first?.exercises == ExerciseList(groups: [["front-squat"], ["pull-up", "bench-press"]]))
        #expect(result.reply.contains("\(names[0]), \(names[1]) + \(names[2])"))
        #expect(actions.perform(.createWorkout(name: "Full", exercises: ["\(names[1]) + Belt Squat"]), earlier: []).change == nil)
    }
}
