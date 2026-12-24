// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

@Suite struct RewardTests {
    private func rewards(_ sessions: [LoggedSession], rest: [String] = [], today: String = "2026-12-24") -> Rewards {
        Rewards(history: History(sessions), catalog: catalog,
                log: DayLog(restDays: Set(rest.map(day)), doneDays: Set(sessions.map(\.day)), firstDay: day("2026-01-01"), today: day(today)))
    }

    /// "225 lb" for each trophy of a goal, oldest first.
    private func earned(_ goal: Goal, _ rewards: Rewards) -> [String] {
        rewards.trophies.filter { $0.track.goal == goal }.map { Format.amount($0.amount, goal) }
    }

    @Test func eachUnitHasAsManySteps() {
        for goal in Goal.allCases {
            for kind in ExerciseKind.allCases {
                for equipment in ["barbell", "dumbbell", "cable"] {
                    let steps = Steps.of(goal, kind: kind, equipment: equipment)
                    #expect(steps.imperial.count == steps.metric.count)
                    #expect(steps.imperial == steps.imperial.sorted() && steps.metric == steps.metric.sorted())
                }
            }
        }
    }

    @Test func aHeavierSetEarnsTheNextPlate() {
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(135, 5)])]),
                               session("2026-12-03", [logged("bench-press", [weighted(180, 5)])]),
                               session("2026-12-05", [logged("bench-press", [weighted(185, 1), weighted(135, 8)])])])
        #expect(earned(.weight, rewards) == ["135 lb", "185 lb"])
        #expect(rewards.trophies.last { $0.track.goal == .weight }?.day == day("2026-12-05"))
    }

    @Test func aStrongStartIsOneTrophy() {
        #expect(earned(.weight, rewards([session("2026-12-01", [logged("bench-press", [weighted(225, 5)])])])) == ["225 lb"])
    }

    @Test func theUnitItWasEnteredInDecides() {
        // 100 kg is 220 lb: a full plate more on a metric bar, but not 225 lb.
        #expect(earned(.weight, rewards([session("2026-12-01", [logged("bench-press", [weighted(100, 5, .kg)])])])) == ["100 kg"])
        #expect(earned(.weight, rewards([session("2026-12-01", [logged("bench-press", [weighted(220, 5)])])])) == ["185 lb"])
        // The same plates in the other unit are the same trophy.
        #expect(earned(.weight, rewards([session("2026-12-01", [logged("bench-press", [weighted(100, 5, .kg)])]),
                                         session("2026-12-03", [logged("bench-press", [weighted(225, 5)])])])) == ["100 kg"])
    }

    @Test func warmUpsEarnNothing() {
        var bench = logged("bench-press", [weighted(225, 5), weighted(135, 5)])
        bench.sets[0].isWarmUp = true
        let rewards = rewards([session("2026-12-01", [bench])])
        #expect(earned(.weight, rewards) == ["135 lb"])
    }

    @Test func pullUpsCountRepsAndAddedWeight() {
        let rewards = rewards([session("2026-12-01", [logged("pull-up", [weighted(-40, 20), weighted(nil, 6)])]),
                               session("2026-12-03", [logged("pull-up", [weighted(45, 5), weighted(nil, 10)])])])
        #expect(earned(.reps, rewards) == ["5", "10"])
        #expect(earned(.weight, rewards) == ["45 lb"])
    }

    @Test func holdsWalksAndCarries() {
        let rewards = rewards([session("2026-12-01", [
            logged("high-plank", [SetValues(seconds: 95)]),
            logged("incline-treadmill-walk", [SetValues(seconds: 1300, distance: 5, distanceUnit: .km)]),
            logged("dumbbell-farmers-walk", [SetValues(weight: 70, weightUnit: .lb, distance: 100, distanceUnit: .ft)]),
        ])])
        #expect(earned(.time, rewards) == ["1:30", "20:00"])
        #expect(earned(.distance, rewards) == ["5 km", "100 ft"])
        #expect(earned(.weight, rewards) == ["70 lb"])
    }

    @Test func setsAndRepsAddUp() {
        let sessions = (1...9).map { session("2026-12-0\($0)", [logged("bench-press", [weighted(95, 10), weighted(95, 10), weighted(95, 10)])]) }
        let rewards = rewards(sessions)
        #expect(earned(.totalReps, rewards) == ["100"] && earned(.sets, rewards) == ["25"])
        let standing = rewards.standings(for: "bench-press", units: lb).first { $0.track.goal == .totalReps }
        #expect(standing?.now.value == 270 && standing?.next?.value == 500)
        #expect(abs((standing?.fraction ?? 0) - 270.0 / 500) < 1e-9 && abs((standing?.closeness ?? 0) - 170.0 / 400) < 1e-9)
    }

    @Test func theClosestIsMeasuredFromTheLastTrophy() {
        // 190 of 225 lb is far along, but only an eighth of the way from 185. The streak of one day is a seventh.
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(190, 1)]), logged("one-arm-kettlebell-row", [weighted(28, 1)])])])
        let closest = rewards.closest(3, among: ["bench-press", "one-arm-kettlebell-row"], units: lb)
        #expect(closest.map(\.track) == [Track(goal: .weight, exerciseID: "one-arm-kettlebell-row"), Track(goal: .streak), Track(goal: .weight, exerciseID: "bench-press")])
    }

    @Test func aRestDayCanFinishAStreak() {
        let done = ["2026-12-01", "2026-12-03", "2026-12-05"].map { session($0, [logged("bench-press", [weighted(95, 5)])]) }
        let rest = ["2026-12-02", "2026-12-04", "2026-12-06", "2026-12-07"]
        let rewards = rewards(done, rest: rest)
        let streak = rewards.trophies.first { $0.track.goal == .streak }
        #expect(streak?.day == day("2026-12-07") && streak?.session == nil)
        #expect(self.rewards(done, rest: rest, today: "2026-12-06").trophies.allSatisfy { $0.track.goal != .streak })
    }

    @Test func xpAddsUp() {
        let first = session("2026-12-01", [logged("bench-press", [weighted(135, 5), weighted(135, 5)])])
        let second = session("2026-12-03", [logged("bench-press", [weighted(140, 5)])])
        let rewards = rewards([first, second])
        // A workout, two sets, and the trophies for the weight and the first workout.
        #expect(rewards.xp(of: first.id) == 50 + 20 + 200)
        // A workout, a set, and a new best.
        #expect(rewards.xp(of: second.id) == 50 + 10 + 50)
        #expect(rewards.xp == 380)
        #expect(self.rewards([]).xp == 0)
    }

    @Test func levelsTakeMoreEachTime() {
        #expect([0, 249, 250, 749, 750, 1500].map { Level(xp: $0).number } == [1, 1, 2, 2, 3, 4])
        #expect(Level(xp: 500).fraction == 0.5 && Level(xp: 500).left == 250)
    }

    @Test func otherUnitsChangeNothingThatWasEarned() {
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(185, 5)])])])
        let pounds = rewards.standings(for: "bench-press", units: lb)[0], kilos = rewards.standings(for: "bench-press", units: kg)[0]
        #expect(pounds.next.map { Format.amount($0, .weight) } == "225 lb")
        #expect(kilos.next.map { Format.amount($0, .weight) } == "100 kg")
        #expect(pounds.last == kilos.last)
    }

    @MainActor @Test func aDeletedNumberTakesItsTrophyBack() throws {
        let world = World(at("2026-12-24", 12)), workout = world.workout(["bench-press"])
        let logged = world.log(workout, on: "2026-12-20", [[weighted(225, 5)]])
        #expect(world.library.rewards.trophies.contains { $0.track.goal == .weight && $0.amount.value == 225 })
        let exercise = logged.exercises[0]
        #expect(world.library.correct(session: logged.id, exercise: exercise.id, row: exercise.sets[0].id, [.weight: 125]))
        #expect(earned(.weight, world.library.rewards) == ["95 lb"])
    }
}
