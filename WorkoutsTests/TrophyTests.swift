// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// What trophies are made of, and who stands on them.
@Suite struct TrophyTests {
    private func rewards(_ sessions: [LoggedSession]) -> Rewards {
        Rewards(history: History(sessions), catalog: catalog,
                log: DayLog(restDays: [], doneDays: Set(sessions.map(\.day)), firstDay: day("2026-01-01"), today: day("2026-12-24")))
    }

    private let bench = Track(goal: .weight, subject: .exercise("bench-press"))

    @Test(arguments: 1...20)
    func everyGoalGoesFromCopperToOpal(count: Int) {
        let materials = (1...count).map { TrophyMaterial(step: $0, of: count) }
        #expect(materials.first == .copper && (count == 1 || materials.last == .opal))
        #expect(materials == materials.sorted())
        // Each step is a better material until there is none left.
        #expect(Set(materials).count == min(count, TrophyMaterial.allCases.count))
    }

    @Test func fewerStepsLeaveOutBronzeFirst() {
        #expect((1...9).map { TrophyMaterial(step: $0, of: 9) } == TrophyMaterial.allCases.filter { $0 != .bronze })
        #expect((1...7).map { TrophyMaterial(step: $0, of: 7) } == [.copper, .iron, .silver, .gold, .diamond, .emerald, .opal])
    }

    @Test func aHeavierSetIsABetterMaterial() {
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(95, 5)])]), session("2026-12-03", [logged("bench-press", [weighted(135, 5)])]),
                               session("2026-12-05", [logged("bench-press", [weighted(275, 5)])])])
        #expect(rewards.trophies.filter { $0.track == bench }.map(\.material) == [.copper, .iron, .gold])
        #expect(rewards.standing(bench, units: lb)?.material == .diamond)
    }

    @Test func theCollectionHasTheBestOfEachGoal() {
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(95, 5)])]), session("2026-12-03", [logged("bench-press", [weighted(185, 5)])]),
                               session("2026-12-05", [logged("front-squat", [weighted(95, 5)])])])
        let collection = rewards.collection
        #expect(collection.count == Set(rewards.trophies.map(\.track)).count)
        #expect(collection.first?.track == bench && collection.first?.material == .bronze)
        #expect(collection.map(\.material) == collection.map(\.material).sorted(by: >))
        // Of two in the same material, the newer one comes first.
        #expect(collection.dropFirst().first?.track == Track(goal: .weight, subject: .exercise("front-squat")))
    }

    @Test func theLadderCountsStepsThatWereSkipped() {
        let rewards = rewards([session("2026-12-01", [logged("bench-press", [weighted(185, 5)])]), session("2026-12-03", [logged("bench-press", [weighted(225, 5)])])])
        let ladder = rewards.ladder(bench, units: lb)
        #expect(ladder.map(\.amount.value) == Steps.bar.imperial && ladder.map(\.step) == Array(1...17))
        #expect(ladder.filter(\.isEarned).map(\.material) == [.copper, .iron, .bronze, .silver])
        #expect(ladder.prefix(5).map(\.day) == [day("2026-12-01"), day("2026-12-01"), day("2026-12-01"), day("2026-12-03"), nil])
        #expect(ladder.dropFirst(9).allSatisfy { $0.material == .opal && !$0.isEarned })
    }

    @Test func whatWasEarnedKeepsItsUnit() {
        let ladder = rewards([session("2026-12-01", [logged("bench-press", [weighted(135, 5)])])]).ladder(bench, units: kg)
        #expect(ladder.prefix(3).map { Format.amount($0.amount, .weight) } == ["95 lb", "135 lb", "80 kg"])
    }

    @Test func aGoalThatWasNeverTriedHasNoLadder() { #expect(rewards([]).ladder(bench, units: lb).isEmpty) }

    @Test func everyPictureIsInTheApp() {
        for statue in Statue.allCases {
            for material in TrophyMaterial.allCases {
                let picture = TrophyPictures.Request(statue: statue, material: material, pixels: 300)
                #expect(TrophyPictures.url(picture) != nil, "\(picture.name)")
            }
        }
    }

    @Test func aPictureIsReadInTheSizeItIsShown() async {
        let image = await TrophyPictures.shared.load(.init(statue: .squat, material: .gold, pixels: 300))
        #expect(image?.width == 300 && image?.height == 300)
    }

    @Test(arguments: [
        ("bench-press", Statue.bench), ("incline-db-press", .bench), ("front-squat", .squat), ("romanian-deadlift", .deadlift), ("pull-up", .pullup),
        ("kneeling-cable-row", .row), ("one-arm-kettlebell-row", .row), ("bulgarian-split-squat", .lunge), ("reverse-plank-dips", .dips), ("high-plank", .plank), ("glute-bridge", .hipthrust),
        ("dumbbell-farmers-walk", .carry), ("incline-treadmill-walk", .run), ("rowing-machine", .row), ("cycling", .legs), ("crow-pose", .stretch),
        ("bench-hamstring-stretch", .stretch), ("kettlebell-swing", .swing), ("dumbbell-snatch", .snatch), ("machine-preacher-curl", .curl), ("barbell-wrist-curl", .arms),
        ("cable-lateral-raise", .raise), ("landmine-press", .press), ("ring-dips", .dips), ("hollow-body-hold", .plank), ("l-sit", .vsit), ("dead-hang", .back), ("jumping-jacks", .run),
        ("mountain-climbers", .plank), ("battle-ropes", .victory),
    ])
    func statues(id: String, statue: Statue) throws { #expect(Statue(try #require(catalog[id])) == statue) }

    @Test func anExerciseOfTheUsersStandsForThePartItTrains() {
        func own(_ bodyPart: String, _ kind: ExerciseKind) -> Exercise {
            Exercise(id: "3F2504E0", name: "Mine", category: "strength", equipment: nil, bodyPart: bodyPart, primaryMuscles: [], secondaryMuscles: [], met: 4,
                     isPerSide: false, kind: kind, implements: 1)
        }
        #expect(Statue(own("chest", .weighted)) == .chest && Statue(own("core", .hold)) == .plank)
        #expect(Statue(own("full_body", .cardio)) == .run && Statue(own("full_body", .carry)) == .carry)
    }
}
