// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

@Suite struct CatalogTests {
    @Test func everyExerciseLoads() {
        #expect(catalog.exercises.count == 710)
        #expect(Set(catalog.exercises.map(\.id)).count == 710)
        #expect(catalog.exercises.allSatisfy { !$0.name.isEmpty && !$0.instructions.isEmpty && !$0.fields.isEmpty })
    }

    @Test func everyOverrideNamesARealExercise() throws {
        struct File: Decodable { let overrides: [String: ExerciseOverride] }
        let url = try #require(Bundle.main.url(forResource: "ExerciseOverrides", withExtension: "json"))
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        for id in file.overrides.keys { #expect(catalog[id] != nil, "\(id) is not in the dataset") }
    }

    @Test(arguments: [
        ("incline-db-press", ExerciseKind.weighted), ("front-squat", .weighted), ("dumbbell-snatch", .weighted),
        ("pull-up", .bodyweight), ("ring-dips", .bodyweight), ("box-jump", .bodyweight), ("weighted-pull-up", .bodyweight),
        ("assisted-pull-ups", .bodyweight), ("glute-bridge", .bodyweight),
        ("band-pull-apart", .repsOnly), ("banded-squat", .repsOnly), ("banded-push-up", .repsOnly), ("cat-cow", .repsOnly),
        ("high-plank", .hold), ("bench-hamstring-stretch", .hold), ("barbell-zercher-hold", .hold), ("banded-calf-stretch", .hold),
        ("incline-treadmill-walk", .cardio), ("rowing-machine", .cardio), ("running", .cardio),
        ("dumbbell-farmers-walk", .carry), ("suitcase-carry", .carry), ("sandbag-carry", .carry),
        ("burpees", .repsOnly), ("jumping-jacks", .repsOnly), ("high-knees", .hold), ("mountain-climbers", .hold), ("battle-ropes", .hold),
    ])
    func kinds(id: String, kind: ExerciseKind) { #expect(catalog[id]?.kind == kind) }

    @Test func noCarryIsLeftAsAHold() {
        for exercise in catalog.exercises where exercise.name.contains("Carry") || exercise.name.contains("Farmer") {
            #expect(exercise.kind == .carry, "\(exercise.id)")
        }
    }

    @Test func nothingWithoutAWeightIsWeighted() {
        let unloaded: Set<String> = ["pull_up_bar", "rings", "stability_ball", "bosu_ball", "suspension_trainer", "ab_wheel", "flat_bench"]
        for exercise in catalog.exercises where exercise.equipment == nil || unloaded.contains(exercise.equipment!) {
            #expect(exercise.kind != .weighted, "\(exercise.id)")
        }
    }

    @Test(arguments: [
        ("incline-db-press", 2), ("single-arm-db-row", 1), ("db-goblet-squat", 1), ("goblet-squat", 1), ("kettlebell-swing", 1),
        ("double-kettlebell-clean", 2), ("bulgarian-split-squat", 2), ("front-squat", 1), ("dumbbell-farmers-walk", 2),
    ])
    func implements(id: String, count: Int) { #expect(catalog[id]?.implements == count) }

    @Test(arguments: [
        ("incline-treadmill-walk", [SetField.time, .distance, .incline, .speed]),
        ("stationary-bike", [.time, .distance, .level]), ("air-bike", [.time, .distance, .level]),
        ("elliptical-trainer", [.time, .distance, .level]), ("stair-climber", [.time, .distance, .level]),
        ("rowing-machine", [.time, .distance]), ("ski-erg", [.time, .distance]), ("running", [.time, .distance]),
        ("high-plank", [.time]), ("barbell-zercher-hold", [.weight, .time]), ("pull-up", [.reps, .weight]),
        ("dumbbell-farmers-walk", [.weight, .distance]), ("band-pull-apart", [.reps]),
    ])
    func fields(id: String, fields: [SetField]) { #expect(catalog[id]?.fields == fields) }

    @Test func swapsStayInTheGroupAndPutSharedMusclesFirst() throws {
        let press = try #require(catalog["incline-db-press"])
        let swaps = catalog.swaps(for: press)
        #expect(swaps.count == 5)
        #expect(swaps.allSatisfy { $0.variationGroup == press.variationGroup && $0.id != press.id })
        #expect(swaps.allSatisfy { $0.primaryMuscles.contains("pectoralis_major") })
        #expect(swaps.prefix(3).contains { $0.id == "incline-bench-press" })

        for exercise in catalog.exercises where exercise.variationGroup != nil {
            let shares = catalog.swaps(for: exercise).map { !Set($0.primaryMuscles).isDisjoint(with: exercise.primaryMuscles) }
            #expect(shares == shares.sorted { $0 && !$1 }, "\(exercise.id)")
        }
    }

    @Test func swapsWithoutAGroupMatchMuscleAndMechanic() throws {
        let row = try #require(catalog["kneeling-cable-row"])
        #expect(row.variationGroup == nil)
        let swaps = catalog.swaps(for: row)
        #expect(!swaps.isEmpty && swaps.count <= 5)
        #expect(swaps.allSatisfy { $0.mechanic == row.mechanic && !Set($0.primaryMuscles).isDisjoint(with: row.primaryMuscles) })
    }

    @Test func searchMatchesNamesInAnyWordOrder() {
        #expect(catalog.search("press incline dumb").contains { $0.id == "incline-db-press" })
        #expect(catalog.search("zzz").isEmpty)
        #expect(catalog.search("", muscles: [.calves]).allSatisfy { !Set($0.primaryMuscles).isDisjoint(with: ["gastrocnemius", "soleus"]) })
        #expect(catalog.search("", equipment: ["rower"]).map(\.id) == ["rowing-machine"])
        #expect(catalog.search("", equipment: [Exercise.noEquipment]).allSatisfy { $0.equipment == nil })
    }

    @Test(arguments: [
        ("cable internal rotations", "cable-internal-rotation"), ("band internal rotation", "band-shoulder-internal-rotation"),
        ("reverse cable crossovers", "cable-reverse-fly"), ("cable crossover", "cable-fly"), ("reverse pec deck", "machine-reverse-fly"),
        ("pullup", "pull-up"), ("pull up", "pull-up"), ("pushups", "push-up"), ("sit-ups", "sit-ups"), ("db bench", "db-bench-press"),
        ("rdl", "romanian-deadlift"), ("ohp", "ohp"), ("military press", "ohp"), ("trap bar deadlift", "hex-bar-deadlift"),
        ("triceps pushdown", "tricep-pushdown"), ("crunches", "cable-crunch"), ("incline dumbbell flyes", "incline-dumbbell-fly"),
        ("farmers walk", "dumbbell-farmers-walk"), ("abductor", "hip-abduction"),
    ])
    func searchKnowsWhatPeopleCallIt(text: String, id: String) {
        #expect(catalog.search(text).contains { $0.id == id }, "\(catalog.search(text).map(\.id))")
    }

    @Test func searchMatchesTheBeginningOfWords() {
        #expect(!catalog.search("chin").contains { $0.name.contains("Machine") })
        #expect(catalog.search("cable crossover").map(\.id) == ["cable-fly", "cable-reverse-fly"])
    }

    @Test func theDatasetWinsOverAnExerciseOfOurOwn() throws {
        func file(_ name: String) -> Data {
            Data(#"{"exercises":[{"id":"a","name_en":"\#(name)","instructions_en":["x"],"category":"strength","force_type":"pull","mechanic":"isolation","body_part":"arms","met":5,"is_unilateral":false,"is_bodyweight":false,"images":{}}]}"#.utf8)
        }
        let both = try Catalog(json: file("Theirs"), own: file("Ours"), overrides: Data(#"{"overrides":{}}"#.utf8))
        #expect(both.exercises.map(\.name) == ["Theirs"])
    }

    @Test func everyMuscleSlugHasAName() {
        for slug in Set(catalog.exercises.flatMap { $0.primaryMuscles + $0.secondaryMuscles }) {
            #expect(MuscleGroup(slug: slug) != nil, "\(slug)")
        }
    }

    @Test func primaryMusclesOutshineSecondaryAndCardioStaysDark() {
        let walk = catalog["incline-treadmill-walk"]!, press = catalog["incline-db-press"]!
        let both = MuscleLight.intensities(for: [walk, press])
        #expect(both["pectoralis_major"] == 1 && both["anterior_deltoid"] == 0.45 && both["quadriceps"] == nil)
        #expect(MuscleLight.intensities(for: [walk])["quadriceps"] == 1)
    }

    @Test func theHeatmapKnowsEveryMuscle() throws {
        let kit = try #require(ExerciseMedia.bundled().bodyMap)
        let slugs = Set(catalog.exercises.flatMap { $0.primaryMuscles + $0.secondaryMuscles })
        #expect(slugs.filter { kit.layers(for: $0).isEmpty }.sorted() == [])
        #expect(kit.layers(for: "quadratus_lumborum") == kit.layers(for: "erector_spinae"))
        #expect(kit.layers(for: "subscapularis") == kit.layers(for: "rotator_cuff"))
        #expect(kit.layers(for: "rotator_cuff").contains(kit.layers(for: "infraspinatus_teres_minor")))
    }

    @Test func theHeatmapHasBothFiguresFromBothSides() throws {
        let kit = try #require(ExerciseMedia.bundled().bodyMap)
        for sex in Sex.allCases {
            let image = kit.render(["latissimus_dorsi": 1], figure: sex.rawValue, sides: [.front, .back], height: 256, rows: 0...0.5)
            #expect(image?.width == 200 && image?.height == 128)
        }
    }

    @Test func drawnBodyMapsStayUntilThereAreTooMany() throws {
        let kit = try #require(ExerciseMedia.bundled().bodyMap)
        func request(_ muscle: String) -> BodyMap.Request { .init(muscles: [muscle: 1], figure: .male, sides: [.front], crop: .whole, pixels: 256) }
        let chest = request("pectoralis_major"), lats = request("latissimus_dorsi"), quads = request("quadriceps")
        let first = try #require(BodyMapPictures(limit: 0).draw(chest, kit)), pictures = BodyMapPictures(limit: first.bytesPerRow * first.height * 2)
        #expect(pictures.ready(chest) == nil)
        for one in [chest, lats] { #expect(pictures.draw(one, kit) != nil) }
        // The one that was looked at last stays.
        #expect(pictures.ready(chest) != nil && pictures.draw(quads, kit) != nil)
        #expect(pictures.ready(chest) != nil && pictures.ready(quads) != nil && pictures.ready(lats) == nil)
    }

    @Test func aSmallFigureIsSeenFromTheSideOfTheWork() throws {
        let kit = try #require(ExerciseMedia.bundled().bodyMap)
        func side(_ ids: String...) -> BodyMapKit.Side { kit.side(for: ids.map { catalog[$0]! }) }
        #expect(side("bench-press") == .front)
        #expect(side("pull-up", "kneeling-cable-row", "bench-press") == .back)
        #expect(side("pull-up", "bench-press") == .back)
        #expect(side("bench-press", "pull-up") == .front)
        #expect(side("standing-calf-raise", "bench-press") == .back)
        #expect(side() == .front)
    }
}
