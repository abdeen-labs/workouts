// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// What a model may ask for in a chat, and what comes of it. Today is Saturday, December 19.
@MainActor @Suite struct CoachActionTests {
    private let world = World(at("2026-12-19", 18))
    private var library: Library { world.library }

    @discardableResult
    private func perform(_ request: CoachRequest, earlier: [CoachChange] = [], start: @escaping (PlanItem) -> Bool = { _ in false }) -> CoachActions.Result {
        CoachActions(library: library, units: lb, history: library.history, start: start).perform(request, earlier: earlier)
    }

    private func name(_ id: String) -> String { catalog[id]!.name }

    // MARK: Workouts

    @Test func aWorkoutIsSavedOnlyWithExercisesTheAppHas() {
        let refused = perform(.createWorkout(name: "Push", exercises: [name("bench-press"), "Flying Bench Press Deluxe"]))
        #expect(refused.change == nil)
        #expect(refused.reply.contains("“Flying Bench Press Deluxe”"))
        #expect(refused.reply.contains("Closest by name"))
        #expect(library.workouts.isEmpty)
        #expect(perform(.createWorkout(name: "  ", exercises: [name("bench-press")])).change == nil)
        #expect(perform(.createWorkout(name: "Push", exercises: [])).change == nil)
        let saved = perform(.createWorkout(name: " Push ", exercises: [name("bench-press"), name("pull-up")]))
        #expect(library.workouts.map(\.name) == ["Push"])
        #expect(library.workouts[0].exerciseIDs == ["bench-press", "pull-up"])
        #expect(saved.change?.kind == .created(library.workouts[0].id, .init(name: "Push", exercises: ["bench-press", "pull-up"])))
        #expect(perform(.createWorkout(name: "push", exercises: [name("pull-up")])).change == nil, "the name is taken")
    }

    @Test func aWorkoutChangesOnlyWhereItIsAsked() throws {
        let push = world.workout("Push", ["bench-press", "pull-up"])
        library.plan(push, on: day("2026-12-20"))
        #expect(perform(.changeWorkout("Push", name: "", exercises: [])).change == nil)
        #expect(perform(.changeWorkout("Push", name: "", exercises: ["Nonsense"])).change == nil)
        #expect(perform(.changeWorkout("Pull", name: "A", exercises: [])).reply.contains("There are: Push"))
        #expect(push.exerciseIDs == ["bench-press", "pull-up"])
        let renamed = try #require(perform(.changeWorkout("push", name: "Upper", exercises: [])).change)
        #expect(push.name == "Upper")
        #expect(push.exerciseIDs == ["bench-press", "pull-up"])
        let changed = try #require(perform(.changeWorkout("Upper", name: "", exercises: [name("pull-up"), name("incline-db-press")])).change)
        #expect(push.exerciseIDs == ["pull-up", "incline-db-press"])
        #expect(library.openPlans(on: day("2026-12-20"))[0].exerciseIDs == push.exerciseIDs)
        // Only the latest can be taken back. Undoing the rename would take the other change along.
        #expect(!CoachActions.canUndo(renamed, in: library))
        #expect(CoachActions.undo(changed, in: library))
        #expect(push.exerciseIDs == ["bench-press", "pull-up"])
        #expect(CoachActions.undo(renamed, in: library))
        #expect(push.name == "Push")
    }

    @Test func workoutsWithTheSameNameCanBeToldApart() {
        #expect(CoachSummary.labels(["Push", "push", "Push (2)", "Legs"]) == ["Push", "push (2)", "Push (2) (2)", "Legs"])
        let first = world.workout("Push", ["bench-press"])
        world.advance(1)
        let second = world.workout("Push", ["pull-up"])
        perform(.changeWorkout("Push (2)", name: "Pull", exercises: []))
        #expect([first.name, second.name] == ["Push", "Pull"])
        #expect(perform(.changeWorkout("Pull", name: "Push", exercises: [])).change == nil)
    }

    @Test func aNewWorkoutThatWasDoneStays() throws {
        let created = try #require(perform(.createWorkout(name: "Push", exercises: [name("bench-press")])).change)
        #expect(CoachActions.canUndo(created, in: library))
        world.log(library.workouts[0], on: "2026-12-19", [[weighted(100, 5)]])
        #expect(!CoachActions.canUndo(created, in: library))
    }

    // MARK: Days

    @Test func daysArePlannedAsAWholeOrNotAtAll() throws {
        let push = world.workout("Push", ["bench-press"]), pull = world.workout("Pull", ["pull-up"])
        library.plan(push, on: day("2026-12-20"))
        for bad in [CoachRequest.Day(day: "2026-12-18", workouts: ["Pull"]), .init(day: "2026-13-01"), .init(day: "soon"), .init(day: "2028-01-01"),
                    .init(day: "2026-12-22", workouts: ["Legs"]), .init(day: "2026-12-22", workouts: ["Pull"], isRest: true), .init(day: "2026-12-21", workouts: ["Push"])] {
            #expect(perform(.plan([.init(day: "2026-12-21", workouts: ["Pull"]), bad])).change == nil, "\(bad)")
        }
        #expect(library.openPlans(on: day("2026-12-21")).isEmpty)

        let result = perform(.plan([.init(day: "2026-12-21", isRest: true), .init(day: "2026-12-20", workouts: ["Pull", "Push"]), .init(day: "2026-12-22")]))
        #expect(result.reply.contains("2026-12-20: Pull, Push (was Push)"))
        #expect(!result.reply.contains("2026-12-22"), "it was empty before")
        #expect(library.openPlans(on: day("2026-12-20")).map(\.workoutID) == [pull.id, push.id])
        #expect(library.openPlans(on: day("2026-12-21")).map(\.isRest) == [true])
        #expect(perform(.plan([.init(day: "2026-12-21", isRest: true)])).change == nil)
        let change = try #require(result.change)
        #expect(CoachActions.undo(change, in: library))
        #expect(library.openPlans(on: day("2026-12-20")).map(\.workoutID) == [push.id])
        #expect(library.openPlans(on: day("2026-12-21")).isEmpty)
    }

    @Test func aPlanThatChangedSinceIsLeftAlone() throws {
        let push = world.workout("Push", ["bench-press"])
        let change = try #require(perform(.plan([.init(day: "2026-12-20", workouts: ["Push"])])).change)
        library.plan(push, on: day("2026-12-20"))
        #expect(!CoachActions.undo(change, in: library))
        #expect(library.openPlans(on: day("2026-12-20")).count == 2)
        // A day that has ended cannot change either.
        let other = try #require(perform(.plan([.init(day: "2026-12-21", workouts: ["Push"])])).change)
        world.advance(3 * 24 * 3600)
        #expect(!CoachActions.canUndo(other, in: library))
    }

    @Test func aDayWithAWorkoutDoneIsNoRestDay() {
        let push = world.workout("Push", ["bench-press"])
        world.log(push, on: "2026-12-19", [[weighted(100, 5)]])
        #expect(perform(.plan([.init(day: "2026-12-19", isRest: true)])).change == nil)
        #expect(perform(.plan([.init(day: "2026-12-19", workouts: ["Push"])])).change != nil)
    }

    @Test func startingUsesTodaysPlan() throws {
        let app = world.app()
        let push = app.library.saveWorkout(nil, name: "Push", exercises: ["bench-press"])
        app.library.plan(push, on: app.today)
        func begin(_ name: String) -> String {
            CoachActions(library: app.library, units: lb, history: app.library.history, start: app.coach.start).perform(.startWorkout(name), earlier: []).reply
        }
        #expect(begin("Legs").contains("no saved workout"))
        #expect(begin("Push").hasPrefix("Started Push"))
        #expect(app.engine?.session.name == "Push")
        #expect(app.library.openPlans(on: app.today).isEmpty)
        #expect(app.library.plans[app.today]?.count == 1)
        #expect(begin("Push").contains("Another workout is running"))
    }

    // MARK: Exercises and the log

    @Test func restIsSetForOneExercise() throws {
        #expect(perform(.setRest(exercise: name("bench-press"), seconds: 5)).change == nil)
        #expect(perform(.setRest(exercise: name("bench-press"), seconds: 120)).change == nil, "it is that already")
        let change = try #require(perform(.setRest(exercise: name("bench-press"), seconds: 200)).change)
        #expect(library.restLength(for: "bench-press") == 200)
        #expect(library.restLength(for: "pull-up") == 120)
        #expect(CoachActions.undo(change, in: library))
        #expect(library.restLength(for: "bench-press") == 120)
    }

    @Test func aNumberInTheLogChangesOnlyAfterATap() throws {
        let app = world.app()
        let push = world.workout("Push", ["bench-press", "pull-up"])
        world.log(push, on: "2026-12-18", [[weighted(100, 5), weighted(105, 4)], [weighted(nil, 8)]])
        func correct(_ set: Int, _ numbers: [SetField: Double], exercise: String = "bench-press", day: String = "2026-12-18") -> CoachActions.Result {
            perform(.correctSet(day: day, exercise: name(exercise), set: set, numbers: numbers))
        }
        // No new sets, no new numbers and no sets that stop being one.
        for refused in [correct(3, [.weight: 110]), correct(0, [.weight: 110]), correct(2, [.weight: 110, .time: 30]), correct(2, [.reps: 0]), correct(2, [.weight: 105]), correct(2, [.weight: -5]), correct(2, [:]),
                        correct(2, [.weight: .infinity]), correct(1, [.weight: 20], exercise: "pull-up"), correct(1, [.weight: 1], day: "2026-12-17")] {
            #expect(refused.change == nil)
            #expect(!refused.reply.contains("Not changed yet"))
        }
        let change = try #require(correct(2, [.weight: 110, .reps: 6]).change)
        #expect(change.state == .asking)
        #expect(library.history.lastSets(for: "bench-press").map(\.values.weight) == [100, 105])
        guard case .corrected(let wrong) = change.kind else { return #expect(Bool(false)) }
        app.library.reload()
        app.coach.correct(wrong)
        library.reload()
        #expect(library.history.lastSets(for: "bench-press").map(\.values.weight) == [100, 110])
        #expect(library.history.lastSets(for: "bench-press").map(\.values.reps) == [5, 6])
        #expect(perform(.correctSet(day: "2026-12-18", exercise: name("bench-press"), set: 1, numbers: [.reps: 6]), earlier: []).change != nil)
    }

    @Test func aLoggedWorkoutGoesOnlyAfterATap() throws {
        let app = world.app()
        world.log(world.workout("Push", ["bench-press"]), on: "2026-12-18", [[weighted(100, 5)]])
        world.log(world.workout("Pull", ["pull-up"]), on: "2026-12-18", [[weighted(nil, 8)]])
        for (day, workout, reason) in [("2026-12-17", "", "no workout"), ("2026-12-18", "", "several"), ("2026-12-18", "Legs", "There is: Push"), ("Friday", "", "is not a day")] {
            let refused = perform(.deleteLogged(day: day, workout: workout))
            #expect(refused.change == nil && refused.reply.contains(reason))
        }
        let change = try #require(perform(.deleteLogged(day: "2026-12-18", workout: "push")).change)
        #expect(change.state == .asking && library.history.sessions.count == 2)
        #expect(!CoachActions.canUndo(change, in: library))
        guard case .erased(let done) = change.kind else { return #expect(Bool(false)) }
        app.library.reload()
        app.coach.erase(done)
        library.reload()
        #expect(library.history.sessions.map(\.name) == ["Pull"] && library.workouts.count == 2)
    }

    @Test func exercisesAreFoundByNameMuscleAndEquipment() {
        let presses = perform(.findExercises(words: "incline press", muscle: "chest", equipment: "dumbbells")).reply
        #expect(presses.contains(name("incline-db-press")))
        #expect(!presses.contains(name("bench-press")))
        #expect(perform(.findExercises(words: "", muscle: "Legs", equipment: "barbell")).reply.contains(name("front-squat")))
        #expect(perform(.findExercises(words: "", muscle: "front delts", equipment: "")).reply.contains("Narrow it down") || !perform(.findExercises(words: "", muscle: "front delts", equipment: "")).reply.contains("no muscle"))
        #expect(perform(.findExercises(words: "", muscle: "wings", equipment: "")).reply.contains("Use one of: "))
        #expect(perform(.findExercises(words: "", muscle: "", equipment: "sword")).reply.contains("Use one of: "))
        // What they have done comes first.
        world.log(world.workout(["pull-up"]), on: "2026-12-18", [[weighted(nil, 8)]])
        #expect(perform(.findExercises(words: "", muscle: "", equipment: "")).reply.hasPrefix(name("pull-up")))
    }

    @Test func theLogGoesBackFurtherThanFourWeeks() {
        let push = world.workout("Push", ["bench-press"])
        world.log(push, on: "2026-03-02", [[weighted(95, 5)]])
        world.log(push, on: "2026-12-18", [[weighted(135, 5)]])
        let all = perform(.showLog(from: "", to: "")).reply
        #expect(all.contains("2026-03-02 to 2026-12-19: 2 workouts"))
        #expect(all.contains("95 × 5"))
        #expect(!perform(.showLog(from: "2026-04-01", to: "")).reply.contains("95 × 5"))
        #expect(perform(.showLog(from: "2026-04-01", to: "2026-05-01")).reply.contains("Nothing logged"))
        #expect(perform(.showLog(from: "spring", to: "")).reply.contains("is not a day"))
        let bench = perform(.showExercise(name("bench-press"))).reply
        #expect(bench.contains("2026-03-02: 95 × 5"))
        #expect(bench.contains("In these workouts: Push."))
        // The dataset's instructions may not be passed on.
        for step in catalog["bench-press"]!.instructions { #expect(!bench.contains(step)) }
    }

    // MARK: Words

    @Test func aChangeShowsWhatIsDifferent() {
        func lines(_ before: [String], _ after: [String]) -> [WorkoutFace.Line] {
            ChangeWords.lines(.init(name: "Push", exercises: ExerciseList(before)), .init(name: "Push", exercises: ExerciseList(after))) { $0 }
        }
        #expect(lines(["a", "b"], ["b", "c"]) == [.init(name: "b"), .init(name: "c", look: .added), .init(name: "a", look: .removed)])
        #expect(lines(["a", "b"], ["b", "a"]) == [.init(name: "b"), .init(name: "a")])
        #expect(lines(["a"], ["a", "a"]) == [.init(name: "a"), .init(name: "a", look: .added)])
    }

    @Test func aCorrectionShowsTheWholeSet() {
        let id = UUID()
        func words(_ kind: ExerciseKind, _ before: SetValues, _ numbers: [SetField: Double]) -> [String] {
            let wrong = CoachChange.Correction(session: id, exercise: id, row: id, exerciseID: "bench-press", kind: kind, day: day("2026-12-18"), set: 2, before: before, numbers: numbers)
            return [wrong.before, wrong.after].map { ChangeWords.set($0, wrong, lb) }
        }
        #expect(words(.weighted, weighted(100, 5), [.weight: 105]) == ["100 × 5", "105 × 5"])
        let walk = SetValues(seconds: 65, distance: 31, distanceUnit: .mi, incline: 10)
        #expect(words(.cardio, walk, [.time: 3900, .distance: 3.1]) == ["1:05, 31.00 mi", "1:05:00, 3.10 mi"])
        #expect(words(.cardio, walk, [.incline: 12]) == ["incline 10", "incline 12"])
        #expect(words(.cardio, walk, [.incline: 12, .time: 3900]) == ["1:05, 31.00 mi, incline 10", "1:05:00, 31.00 mi, incline 12"])
    }

    /// The card of a new workout says when it is planned.
    @Test func aPlanOfNewWorkoutsNeedsNoCard() {
        let push = UUID(), pull = UUID()
        func created(_ id: UUID) -> CoachChange { CoachChange(.created(id, .init(name: "New", exercises: []))) }
        func plan(_ days: [(before: [UUID?], after: [UUID?])]) -> CoachChange {
            func planned(_ ids: [UUID?]) -> [CoachChange.Planned] { ids.map { .init(workoutID: $0, name: "New") } }
            return CoachChange(.planned(days.enumerated().map { .init(day: day("2026-12-20").adding($0), before: planned($1.before), after: planned($1.after)) }))
        }
        let one = created(push), other = created(pull), friday = plan([([], [push])]), both = plan([([], [push]), ([], [pull])])
        #expect(ChangeCards.Shown.all([one, friday]) == [.init(change: one, plan: friday)])
        #expect(ChangeCards.Shown.all([one, other, both]) == [.init(change: one), .init(change: other)])
        // What the card of the workout does not say has a card of its own.
        for told in [plan([([pull], [push])]), plan([([], [push]), ([], [nil])]), plan([([], [push]), ([], [push])]), plan([([], [pull])]), plan([([push], [])])] {
            #expect(ChangeCards.Shown.all([one, told]) == [.init(change: one), .init(change: told)])
        }
    }
}
