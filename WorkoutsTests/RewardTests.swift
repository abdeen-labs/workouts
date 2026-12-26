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
        for subject in [.training] + Lift.allCases.map(Track.Subject.lift) + Track.Subject.groups {
            for goal in Goal.allCases {
                let steps = Steps.of(Track(goal: goal, subject: subject))
                for numbers in [steps.imperial, steps.metric] {
                    #expect(numbers.count == TrophyMaterial.allCases.count && numbers == Set(numbers).sorted())
                }
            }
        }
    }

    @Test(arguments: [(Lift.squat, Steps.squat), (.deadlift, .squat), (.hipThrust, .squat), (.bench, .bench), (.row, .bench), (.olympic, .bench), (.press, .overhead),
                      (.swing, .hand), (.carry, .hand), (.pullUp, .added), (.dips, .added), (.pulldown, .stack), (.curl, .arm), (.triceps, .arm), (.raise, .raise),
                      (.lunge, .overhead), (.calfRaise, .bench)])
    func aLiftHasTheWeightsThatFitIt(lift: Lift, steps: Steps) {
        #expect(lift.goals.contains(.weight) && Steps.of(Track(goal: .weight, subject: .lift(lift))) == steps)
    }

    @Test func everyRowCountsForRows() {
        // 20 sets of each are 60 sets of rows, and the most weight is the cable's.
        let rewards = rewards([session("2026-12-01", [
            logged("one-arm-kettlebell-row", Array(repeating: weighted(50, 10), count: 20)), logged("seated-cable-row", Array(repeating: weighted(200, 10), count: 20)),
            logged("barbell-row", Array(repeating: weighted(135, 5), count: 20)),
        ])])
        #expect(now(.sets, of: .lift(.row), rewards) == 60 && now(.weight, of: .lift(.row), rewards) == 200)
        #expect(earned(.sets, rewards) == ["50"] && earned(.weight, rewards) == ["185 lb"])
        #expect(now(.sets, of: .equipment(.kettlebell), rewards) == 20)
    }

    @Test(arguments: [("incline-db-press", 70.0, "135 lb"), ("chest-press-machine", 160, "155 lb"), ("hack-squat", 320, "315 lb"), ("db-goblet-squat", 100, "95 lb"),
                      ("barbell-curl", 95, "95 lb"), ("tricep-pushdown", 60, "60 lb"), ("cable-lateral-raise", 30, "30 lb"), ("db-lunge", 50, "95 lb")])
    func whateverItIsLiftedWithCountsForTheWeight(id: String, weight: Double, trophy: String) {
        // Two dumbbells are one weight: 70 lb in each hand are 140.
        #expect(earned(.weight, rewards([session("2026-12-01", [logged(id, [weighted(weight, 8)])])])) == [trophy])
    }

    @Test func aLiftCountsAllOfItsExercisesForTheWeight() {
        for exercise in catalog.exercises where exercise.kind == .weighted {
            guard let lift = Lift(exercise), !lift.addsWeight, lift.goals.contains(.weight) else { continue }
            #expect(lift.counts(.weight, of: exercise), "\(exercise.id)")
        }
    }

    @Test func whatIsNoLiftCountsForItsGroupsAlone() {
        // A leg press is not a squat, and a walk is not a run.
        let rewards = rewards([session("2026-12-01", [
            logged("leg-press", Array(repeating: weighted(150, 10), count: 70)), logged("incline-treadmill-walk", [SetValues(seconds: 3600, distance: 5, distanceUnit: .km)]),
        ])])
        #expect(rewards.trophies.map(\.track.subject) == [.region(.lowerBody), .equipment(.machine)])
        #expect(Lift.allCases.allSatisfy { rewards.standings(for: .lift($0), units: lb).isEmpty })
    }

    @Test func pulldownsCountWhatIsOnTheCable() {
        // With straight arms it is a pullover, another lift, however much is on the cable.
        let rewards = rewards([session("2026-12-01", [
            logged("lat-pulldown", [weighted(150, 8)]), logged("v-bar-lat-pulldown", [weighted(165, 6)]), logged("straight-arm-pulldown", [weighted(250, 10)]),
        ])])
        #expect(now(.weight, of: .lift(.pulldown), rewards) == 165 && now(.sets, of: .lift(.pulldown), rewards) == 2)
        #expect(earned(.weight, rewards) == ["160 lb"])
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

    @Test func holdsRunsAndCarries() {
        let rewards = rewards([session("2026-12-01", [
            logged("high-plank", [SetValues(seconds: 95)]),
            logged("treadmill-running", [SetValues(seconds: 1900, distance: 5, distanceUnit: .km)]),
            logged("dumbbell-farmers-walk", [SetValues(weight: 70, weightUnit: .lb, distance: 100, distanceUnit: .ft)]),
        ])])
        #expect(earned(.time, rewards) == ["1:30", "30:00"])
        #expect(earned(.distance, rewards) == ["5 km", "100 ft"])
        #expect(earned(.weight, rewards) == ["70 lb"])
    }

    @Test func setsAndRepsAddUp() {
        // Of every bench press and every push-up together.
        let sessions = (1...9).map {
            session("2026-12-0\($0)", [logged($0 % 2 == 0 ? "bench-press" : "incline-db-press", Array(repeating: weighted(95, 10), count: 7)),
                                       logged($0 % 2 == 0 ? "push-up" : "diamond-push-ups", Array(repeating: weighted(nil, 10), count: 7))])
        }
        let rewards = rewards(sessions)
        #expect(earned(.totalReps, rewards) == ["500"] && earned(.sets, rewards) == ["50"])
        let standing = rewards.standings(for: .lift(.pushUp), units: lb).first { $0.track.goal == .totalReps }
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
        #expect(Format.trophy(Amount(value: 1300, distance: .ft), .distance) == "1,300 ft" && Format.trophy(Amount(value: 13.1, distance: .mi), .distance) == "13.1 mi")
        // Never rounded up to the trophy.
        #expect(Format.amount(Amount(value: 9999.7, weight: .lb), .volume) == "9,999 lb")
        #expect(Format.amount(Amount(value: 224.96, weight: .lb), .weight) == "224.9 lb")
        // Kept in kilograms, pounds come back a hair short, which is not a tenth less.
        #expect([75.0, 150, 300].map { Format.amount(Amount(value: WeightUnit.lb.fromKg(WeightUnit.lb.toKg($0)), weight: .lb), .weight) } == ["75 lb", "150 lb", "300 lb"])
    }

    @Test func theClosestIsMeasuredFromTheLastTrophy() {
        // 190 of 205 lb is far along, but only a quarter of the way from 185. The first of 25 workouts is less.
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(190, 1)]), logged("ohp", [weighted(90, 1)])])])
        let closest = rewards.closest(3, among: [.lift(.bench), .lift(.press)], units: lb)
        #expect(closest.map(\.track) == [Track(goal: .weight, subject: .lift(.press)), Track(goal: .weight, subject: .lift(.bench)), Track(goal: .workouts)])
    }

    @Test func aGroupWithOneLiftIsNotSuggestedTwice() {
        let rewards = rewards([session("2026-12-01", [logged("bench-press", Array(repeating: weighted(95, 1), count: 40))])])
        let subjects: [Track.Subject] = [.lift(.bench), .equipment(.barbell)]
        #expect(rewards.closest(3, among: subjects, units: lb).map(\.track.subject) == [.lift(.bench), .training])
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
        let pounds = rewards.standings(for: .lift(.bench), units: lb)[0], kilos = rewards.standings(for: .lift(.bench), units: kg)[0]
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
