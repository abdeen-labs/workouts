// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// An exercise the user made, because the catalog does not have it.
struct CustomExercise: Codable, Sendable, Equatable, Identifiable {
    var id = "own-\(UUID().uuidString.lowercased())"
    var name = ""
    var kind = ExerciseKind.weighted
    /// Nil is bodyweight.
    var equipment: String?
    /// How many dumbbells or bells the entered weight is for each of.
    var implements = 1
    var isPerSide = false
    var primary: [MuscleGroup] = []
    var secondary: [MuscleGroup] = []
}

extension CustomExercise {
    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What it can be done with, the most common first. The dataset names every machine there is; here they are one.
    static let equipment = [
        Exercise.noEquipment, "barbell", "dumbbell", "cable", "machine", "smith_machine", "kettlebell", "ez_bar", "trap_bar", "plates",
        "resistance_band", "loop_band", "pull_up_bar", "dip_station", "suspension_trainer", "rings", "stability_ball", "medicine_ball",
        "sandbag", "sled", "treadmill", "stationary_bike", "elliptical", "rower", "stair_climber",
    ]

    /// Equipment that comes in pairs, so its weight can be for each of two.
    static let paired: Set<String> = ["dumbbell", "kettlebell"]
}

extension Exercise {
    init(_ custom: CustomExercise) {
        let isCardio = custom.kind == .cardio
        self.init(id: custom.id, name: custom.name, category: isCardio ? "cardio" : "strength",
                  equipment: custom.equipment, bodyPart: custom.primary.first?.bodyPart ?? "full_body",
                  primaryMuscles: custom.primary.flatMap(\.slugs), secondaryMuscles: custom.secondary.flatMap(\.slugs),
                  // The dataset's usual value for lifting, and that of steady cardio.
                  met: isCardio ? 7 : 5, isPerSide: custom.isPerSide, kind: custom.kind, implements: custom.implements)
    }
}

extension MuscleGroup {
    /// The dataset's muscles that light up for this one.
    var slugs: [String] {
        switch self {
        case .chest: ["pectoralis_major"]
        case .frontDelts: ["anterior_deltoid"]
        case .sideDelts: ["lateral_deltoid"]
        case .rearDelts: ["posterior_deltoid"]
        case .rotatorCuff: ["infraspinatus_teres_minor", "supraspinatus"]
        case .lats: ["latissimus_dorsi"]
        case .rhomboids: ["rhomboids"]
        case .traps: ["trapezius"]
        case .lowerBack: ["erector_spinae"]
        case .biceps: ["biceps_brachii"]
        case .triceps: ["triceps_brachii"]
        case .forearms: ["forearm_flexors", "forearm_extensors"]
        case .core: ["rectus_abdominis"]
        case .obliques: ["obliques"]
        case .serratus: ["serratus_anterior"]
        case .glutes: ["gluteus_maximus", "gluteus_medius"]
        case .quads: ["quadriceps"]
        case .hamstrings: ["hamstrings"]
        case .adductors: ["adductors"]
        case .abductors: ["abductors"]
        case .hipFlexors: ["hip_flexors"]
        case .calves: ["gastrocnemius", "soleus"]
        case .shins: ["tibialis_anterior"]
        }
    }

    /// The dataset's name for the part of the body it belongs to.
    var bodyPart: String {
        switch self {
        case .chest, .serratus: "chest"
        case .frontDelts, .sideDelts, .rearDelts, .rotatorCuff: "shoulders"
        case .lats, .rhomboids, .traps, .lowerBack: "back"
        case .biceps, .triceps: "upper_arms"
        case .forearms: "lower_arms"
        case .core, .obliques: "core"
        case .glutes, .quads, .hamstrings, .adductors, .abductors, .hipFlexors: "upper_legs"
        case .calves, .shins: "lower_legs"
        }
    }
}
