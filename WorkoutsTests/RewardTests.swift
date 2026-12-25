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

    @Test func everyGoalHasATrophyInEachMaterial() {
        for goal in Goal.allCases {
            for kind in ExerciseKind.allCases {
                for id in [nil, "front-squat", "bench-press", "ohp", "barbell-curl", "db-shrug", "lateral-raise", "leg-press", "lat-pulldown", "tricep-pushdown", "pull-up"] {
                    for isGroup in [false, true] {
                        let steps = Steps.of(goal, kind: kind, exercise: id.flatMap { catalog[$0] }, isGroup: isGroup)
                        for numbers in [steps.imperial, steps.metric] {
                            #expect(numbers.count == TrophyMaterial.allCases.count && numbers == Set(numbers).sorted())
                        }
                    }
                }
            }
        }
    }

    @Test(arguments: [("front-squat", Steps.squat), ("romanian-deadlift", .squat), ("bench-press", .bench), ("barbell-row", .bench), ("ohp", .overhead), ("barbell-curl", .barCurl),
                      ("incline-db-press", .hand), ("db-shrug", .hand), ("lateral-raise", .handCurl), ("bicep-curl", .handCurl), ("db-fly", .handCurl), ("leg-press", .legPress),
                      ("lat-pulldown", .stack), ("leg-extension", .stack), ("standing-calf-raise", .squat), ("tricep-pushdown", .stackCurl), ("pec-deck", .stackCurl)])
    func aLiftHasTheWeightsThatFitIt(id: String, steps: Steps) throws {
        let exercise = try #require(catalog[id])
        #expect(Steps.of(.weight, kind: exercise.kind, exercise: exercise) == steps)
    }

    /// Twelve weeks of the same two workouts, twice a week each.
    @Test func trophiesAndLevelsTakeMonths() {
        let sets = Array(repeating: weighted(95, 8), count: 4)
        let sessions = (0..<48).map { i in
            session("\(day("2026-09-01").adding(i / 4 * 7 + i % 4 * 2))", (i % 2 == 0 ? ["bench-press", "barbell-row", "ohp", "barbell-curl"] : ["front-squat", "romanian-deadlift", "leg-press", "leg-extension"])
                .map { logged($0, sets) })
        }
        let rewards = rewards(sessions)
        // 96 sets and 768 reps of each exercise.
        #expect(rewards.trophies.filter { [.sets, .totalReps].contains($0.track.goal) && !Track.Subject.groups.contains($0.track.subject) }.allSatisfy { $0.material == .copper })
        #expect(rewards.trophies.filter { $0.track.goal == .workouts }.map(\.material) == [.copper])
        #expect(rewards.trophies.filter { $0.track.goal != .weight }.allSatisfy { $0.material <= .iron })
        #expect((4...6).contains(rewards.level.number))
    }

    @Test func aHeavierSetEarnsTheNextWeight() {
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(135, 5)])]),
                               session("2026-12-03", [logged("bench-press", [weighted(150, 5)])]),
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
        #expect(earned(.weight, rewards([session("2026-12-01", [logged("bench-press", [weighted(220, 5)])])])) == ["205 lb"])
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
        #expect(earned(.reps, rewards) == ["10"])
        #expect(earned(.weight, rewards) == ["45 lb"])
    }

    @Test func holdsWalksAndCarries() {
        let rewards = rewards([session("2026-12-01", [
            logged("high-plank", [SetValues(seconds: 95)]),
            logged("incline-treadmill-walk", [SetValues(seconds: 1900, distance: 5, distanceUnit: .km)]),
            logged("dumbbell-farmers-walk", [SetValues(weight: 70, weightUnit: .lb, distance: 100, distanceUnit: .ft)]),
        ])])
        #expect(earned(.time, rewards) == ["1:30", "30:00"])
        #expect(earned(.distance, rewards) == ["5 km", "100 ft"])
        #expect(earned(.weight, rewards) == ["70 lb"])
    }

    @Test func setsAndRepsAddUp() {
        let sessions = (1...9).map { session("2026-12-0\($0)", [logged("bench-press", Array(repeating: weighted(95, 10), count: 7))]) }
        let rewards = rewards(sessions)
        #expect(earned(.totalReps, rewards) == ["500"] && earned(.sets, rewards) == ["50"])
        let standing = rewards.standings(for: .exercise("bench-press"), units: lb).first { $0.track.goal == .totalReps }
        #expect(standing?.now.value == 630 && standing?.next?.value == 1000)
        #expect(abs((standing?.fraction ?? 0) - 630.0 / 1000) < 1e-9 && abs((standing?.closeness ?? 0) - 130.0 / 500) < 1e-9)
    }

    @Test func volumeAddsUpForEachMuscleGroup() {
        // Two dumbbells of 50 lb for 10 reps are 1,000 lb, and a bench press counts for the chest alone.
        let bench = logged("bench-press", Array(repeating: weighted(225, 10), count: 22))
        let rewards = rewards([session("2026-12-01", [logged("incline-db-press", [weighted(50, 10)]), bench]),
                               session("2026-12-03", [bench, logged("front-squat", [weighted(185, 10)])])])
        #expect(now(.volume, of: .region(.chest), rewards) == 100_000)
        #expect(now(.volume, of: .region(.lowerBody), rewards) == 1850)
        #expect(rewards.standings(for: .region(.arms), units: lb).isEmpty)
        #expect(earned(.volume, rewards, for: .region(.chest)) == ["100,000 lb"])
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
        // 120 sets of two exercises pass 100,000 and 250,000 lb.
        let sets = Array(repeating: weighted(225, 10), count: 60)
        let first = session("2026-12-01", [logged("bench-press", sets), logged("front-squat", sets)])
        #expect(earned(.volume, rewards([first]), for: .equipment(.barbell)) == ["250,000 lb"])
    }

    @Test func bodyWeightEarnsNoVolume() {
        // Otherwise turning Apple Health off would take trophies away.
        var pullUps = session("2026-12-01", [logged("pull-up", [weighted(25, 10), weighted(nil, 10)])])
        let without = rewards([pullUps])
        pullUps.bodyKg = 80
        #expect(now(.volume, of: .region(.back), without) == 250 && now(.volume, of: .region(.back), rewards([pullUps])) == 250)
    }

    @Test func whatComesNextIsAboveTheNumberInOtherUnits() {
        // 247,500 lb are 112,264 kg: past 100,000 kg, which nobody earned with pounds.
        let rewards = rewards([session("2026-12-01", [logged("bench-press", Array(repeating: weighted(225, 10), count: 110))])])
        #expect(earned(.volume, rewards, for: .region(.chest)) == ["100,000 lb"])
        #expect(rewards.standings(for: .region(.chest), units: lb).first?.next?.value == 250_000)
        #expect(rewards.standings(for: .region(.chest), units: kg).first?.next?.value == 250_000)
        #expect(now(.volume, of: .region(.chest), rewards, kg) == 112_264)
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
        // 190 of 205 lb is far along, but only a quarter of the way from 185. The first of 25 workouts is less.
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(190, 1)]), logged("one-arm-kettlebell-row", [weighted(38, 1)])])])
        let closest = rewards.closest(3, among: [.exercise("bench-press"), .exercise("one-arm-kettlebell-row")], units: lb)
        #expect(closest.map(\.track) == [Track(goal: .weight, subject: .exercise("one-arm-kettlebell-row")),
                                         Track(goal: .weight, subject: .exercise("bench-press")), Track(goal: .workouts)])
    }

    @Test func aGroupWithOneExerciseIsNotSuggestedTwice() {
        let rewards = rewards([session("2026-12-01", [logged("pull-up", Array(repeating: weighted(nil, 1), count: 40))])])
        let subjects: [Track.Subject] = [.exercise("pull-up"), .equipment(.bodyweight)]
        #expect(rewards.closest(3, among: subjects, units: lb).map(\.track.subject) == [.exercise("pull-up"), .training])
    }

    @Test func aRestDayCanFinishAStreak() {
        // Every other day of the 30.
        let days = (0..<30).map { "\(day("2026-11-08").adding($0))" }
        let done = days.indices.filter { $0 % 2 == 0 }.map { session(days[$0], [logged("bench-press", [weighted(95, 5)])]) }
        let rest = days.indices.filter { $0 % 2 == 1 }.map { days[$0] }
        let rewards = rewards(done, rest: rest)
        let streak = rewards.trophies.first { $0.track.goal == .streak }
        #expect(streak?.day == day("2026-12-07") && streak?.session == nil)
        #expect(self.rewards(done, rest: rest, today: "2026-12-06").trophies.allSatisfy { $0.track.goal != .streak })
    }

    @Test func xpAddsUp() {
        let first = session("2026-12-01", [logged("bench-press", [weighted(135, 5), weighted(135, 5)])])
        let second = session("2026-12-03", [logged("bench-press", [weighted(140, 5)])])
        let rewards = rewards([first, second])
        // A workout, two sets, and the trophy for the weight.
        #expect(rewards.xp(of: first.id) == 50 + 20 + 100)
        // A workout, a set, and a new best.
        #expect(rewards.xp(of: second.id) == 50 + 10 + 50)
        #expect(rewards.xp == 280)
        #expect(self.rewards([]).xp == 0)
    }

    @Test func levelsTakeMoreEachTime() {
        #expect([0, 999, 1000, 2999, 3000, 6000].map { Level(xp: $0).number } == [1, 1, 2, 2, 3, 4])
        #expect(Level(xp: 2000).fraction == 0.5 && Level(xp: 2000).left == 1000)
    }

    @Test func otherUnitsChangeNothingThatWasEarned() {
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(185, 5)])])])
        let pounds = rewards.standings(for: .exercise("bench-press"), units: lb)[0], kilos = rewards.standings(for: .exercise("bench-press"), units: kg)[0]
        #expect(pounds.next.map { Format.amount($0, .weight) } == "205 lb")
        #expect(kilos.next.map { Format.amount($0, .weight) } == "90 kg")
        #expect(pounds.last == kilos.last)
    }

    @MainActor @Test func aDeletedNumberTakesItsTrophyBack() throws {
        let world = World(at("2026-12-24", 12)), workout = world.workout(["bench-press"])
        let logged = world.log(workout, on: "2026-12-20", [[weighted(225, 5)]])
        #expect(world.library.rewards.trophies.contains { $0.track.goal == .weight && $0.amount.value == 225 })
        let exercise = logged.exercises[0]
        #expect(world.library.correct(session: logged.id, exercise: exercise.id, row: exercise.sets[0].id, [.weight: 140]))
        #expect(earned(.weight, world.library.rewards) == ["135 lb"])
    }
}
