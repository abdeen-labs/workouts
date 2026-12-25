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

    /// "225 lb" for each trophy of a goal, oldest first. Those of a group only when it is named.
    private func earned(_ goal: Goal, _ rewards: Rewards, for group: Track.Subject? = nil) -> [String] {
        rewards.trophies.filter { $0.track.goal == goal && (group.map([$0.track.subject].contains) ?? !Track.Subject.groups.contains($0.track.subject)) }
            .map { Format.amount($0.amount, goal) }
    }

    private func now(_ goal: Goal, of group: Track.Subject, _ rewards: Rewards, _ units: UnitPreference = lb) -> Double? {
        rewards.standings(for: group, units: units).first { $0.track.goal == goal }?.now.value.rounded()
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
        let standing = rewards.standings(for: .exercise("bench-press"), units: lb).first { $0.track.goal == .totalReps }
        #expect(standing?.now.value == 270 && standing?.next?.value == 500)
        #expect(abs((standing?.fraction ?? 0) - 270.0 / 500) < 1e-9 && abs((standing?.closeness ?? 0) - 170.0 / 400) < 1e-9)
    }

    @Test func volumeAddsUpForEachMuscleGroup() {
        // Two dumbbells of 50 lb for 10 reps are 1,000 lb, and a bench press counts for the chest alone.
        let rewards = rewards([session("2026-12-01", [logged("incline-db-press", [weighted(50, 10)]), logged("bench-press", [weighted(225, 10), weighted(225, 10)])]),
                               session("2026-12-03", [logged("bench-press", [weighted(225, 10), weighted(225, 10)]), logged("front-squat", [weighted(185, 10)])])])
        #expect(now(.volume, of: .region(.chest), rewards) == 10_000)
        #expect(now(.volume, of: .region(.lowerBody), rewards) == 1850)
        #expect(rewards.standings(for: .region(.arms), units: lb).isEmpty)
        #expect(earned(.volume, rewards, for: .region(.chest)) == ["10,000 lb"])
        #expect(rewards.trophies.first { $0.track.goal == .volume }?.day == day("2026-12-03"))
    }

    @Test func equipmentCountsVolumeRepsAndSets() {
        let rewards = rewards([session("2026-12-01", [
            logged("incline-db-press", [weighted(50, 10), weighted(50, 8)]), logged("single-arm-db-row", [weighted(60, 10)]),
            logged("bench-press", [weighted(135, 5)]), logged("pull-up", [weighted(nil, 8), weighted(25, 5)]),
            logged("incline-treadmill-walk", [SetValues(seconds: 1300)]), logged("band-pull-apart", [SetValues(reps: 20)]),
        ])])
        // One dumbbell, but both sides.
        #expect(now(.volume, of: .equipment(.dumbbell), rewards) == 3000)
        #expect(now(.totalReps, of: .equipment(.dumbbell), rewards) == 28 && now(.sets, of: .equipment(.dumbbell), rewards) == 3)
        #expect(now(.volume, of: .equipment(.barbell), rewards) == 675)
        #expect(now(.sets, of: .equipment(.bodyweight), rewards) == 2 && now(.totalReps, of: .equipment(.bodyweight), rewards) == 13)
        #expect(now(.volume, of: .equipment(.bodyweight), rewards) == nil)
        #expect(rewards.standings(for: .equipment(.machine), units: lb).isEmpty)
    }

    @Test func oneWorkoutEarnsAGroupOneTrophyForAGoal() {
        // 14 sets of two exercises pass 10,000 and 25,000 lb.
        let sets = Array(repeating: weighted(225, 10), count: 7)
        let first = session("2026-12-01", [logged("bench-press", sets), logged("front-squat", sets)])
        #expect(earned(.volume, rewards([first]), for: .equipment(.barbell)) == ["25,000 lb"])
    }

    @Test func bodyWeightEarnsNoVolume() {
        // Otherwise turning Apple Health off would take trophies away.
        var pullUps = session("2026-12-01", [logged("pull-up", [weighted(25, 10), weighted(nil, 10)])])
        let without = rewards([pullUps])
        pullUps.bodyKg = 80
        #expect(now(.volume, of: .region(.back), without) == 250 && now(.volume, of: .region(.back), rewards([pullUps])) == 250)
    }

    @Test func whatComesNextIsAboveTheNumberInOtherUnits() {
        // 24,750 lb are 11,226 kg: past 10,000 kg, which nobody earned with pounds.
        let rewards = rewards([session("2026-12-01", [logged("bench-press", Array(repeating: weighted(225, 10), count: 11))])])
        #expect(earned(.volume, rewards, for: .region(.chest)) == ["10,000 lb"])
        #expect(rewards.standings(for: .region(.chest), units: lb).first?.next?.value == 25_000)
        #expect(rewards.standings(for: .region(.chest), units: kg).first?.next?.value == 25_000)
        #expect(now(.volume, of: .region(.chest), rewards, kg) == 11_226)
    }

    @Test(arguments: [("ez_bar" as String?, EquipmentGroup.barbell as EquipmentGroup?), ("smith_machine", .machine), ("leg_press", .machine), ("lat_pulldown_machine", .machine),
                      ("cable", .cable), (nil, .bodyweight), ("pull_up_bar", .bodyweight), ("resistance_band", nil), ("medicine_ball", nil)])
    func equipmentGroups(slug: String?, group: EquipmentGroup?) { #expect(EquipmentGroup(slug: slug) == group) }

    @Test func whatATrophyIsForIsShort() {
        #expect([10_000.0, 250_000, 2_500_000].map { Format.trophy(Amount(value: $0, weight: .lb), .volume) } == ["10K lb", "250K lb", "2.5M lb"])
        #expect(Format.trophy(Amount(value: 1800), .time) == "30 min" && Format.trophy(Amount(value: 30), .time) == "0:30 min")
        #expect(Format.trophy(Amount(value: 1), .workouts) == "1 workout" && Format.trophy(Amount(value: 1000), .totalReps) == "1,000 reps")
        // Never rounded up to the trophy.
        #expect(Format.amount(Amount(value: 9999.7, weight: .lb), .volume) == "9,999 lb")
    }

    @Test func theClosestIsMeasuredFromTheLastTrophy() {
        // 190 of 225 lb is far along, but only an eighth of the way from 185. The streak of one day is a seventh.
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(190, 1)]), logged("one-arm-kettlebell-row", [weighted(28, 1)])])])
        let closest = rewards.closest(3, among: [.exercise("bench-press"), .exercise("one-arm-kettlebell-row")], units: lb)
        #expect(closest.map(\.track) == [Track(goal: .weight, subject: .exercise("one-arm-kettlebell-row")), Track(goal: .streak),
                                         Track(goal: .weight, subject: .exercise("bench-press"))])
    }

    @Test func aGroupWithOneExerciseIsNotSuggestedTwice() {
        let rewards = rewards([session("2026-12-01", [logged("bench-press", Array(repeating: weighted(45, 9), count: 11))])])
        let subjects: [Track.Subject] = [.exercise("bench-press"), .equipment(.barbell)]
        // Both are at 99 of 100 reps.
        #expect(subjects.allSatisfy { now(.totalReps, of: $0, rewards) == 99 })
        #expect(rewards.closest(3, among: subjects, units: lb).map(\.track.subject) == [.exercise("bench-press"), .training])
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
        let pounds = rewards.standings(for: .exercise("bench-press"), units: lb)[0], kilos = rewards.standings(for: .exercise("bench-press"), units: kg)[0]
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
