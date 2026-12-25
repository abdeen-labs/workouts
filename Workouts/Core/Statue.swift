// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What a trophy is made of, from the first one to the best.
enum TrophyMaterial: Int, CaseIterable, Sendable, Comparable {
    case copper, iron, bronze, silver, gold, diamond, emerald, ruby, amethyst, opal

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// The material of a step, counted from 1. Every goal starts with copper and ends with opal, however many steps it has: with fewer than
    /// there are materials some are left out, and with more, the steps past the last material stay in it.
    init(step: Int, of count: Int) {
        let missing = max(0, Self.allCases.count - count)
        let used = Self.allCases.filter { !Self.leftOut.prefix(missing).contains($0) }
        self = used[min(max(step, 1), used.count) - 1]
    }

    /// Bronze is the closest to its neighbors.
    private static let leftOut: [Self] = [.bronze, .amethyst, .ruby, .emerald, .silver, .diamond, .iron, .gold]
}

/// Who or what stands on a trophy. The pictures are named after these; see scripts/trophies.
enum Statue: String, CaseIterable, Sendable {
    case chest, back, shoulders, arms, core, legs, calves
    case barbell, dumbbell, kettlebell, cable, machine, handstand
    case victory, flame
    case bench, pushup, squat, deadlift, press, snatch, pullup, row, curl, raise, triceps, dips, lunge, plank, crunch, vsit, hipthrust, swing
    case run, carry, stretch

    /// How much of the picture's height it needs. The rest above it is empty, so that every plinth is as large as the others.
    var height: Double {
        switch self {
        case .plank: 0.56
        case .pushup, .dumbbell: 0.7
        case .barbell, .raise: 0.75
        default: 1
        }
    }

    init(_ region: BodyRegion) {
        self = switch region {
        case .lowerBody: .legs
        case .back: .back
        case .chest: .chest
        case .shoulders: .shoulders
        case .arms: .arms
        case .core: .core
        case .fullBody: .victory
        }
    }

    init(_ equipment: EquipmentGroup) {
        self = switch equipment {
        case .barbell: .barbell
        case .dumbbell: .dumbbell
        case .kettlebell: .kettlebell
        case .cable: .cable
        case .machine: .machine
        case .bodyweight: .handstand
        }
    }

    /// The lift itself where there is a statue of it, and the part of the body it trains where there is none.
    init(_ exercise: Exercise) {
        self = Self.bySport(exercise) ?? Self.byName(exercise.id) ?? exercise.variationGroup.flatMap(Self.byLift) ?? Self.byLift(exercise.id) ?? Self.byBody(exercise)
    }

    private static func bySport(_ exercise: Exercise) -> Statue? {
        if exercise.isStretch || exercise.isPose { return .stretch }
        switch exercise.kind {
        case .carry: return .carry
        case .cardio: return exercise.equipment == "rower" ? .row : exercise.bodyPart == "upper_legs" ? .legs : .run
        default: break
        }
        switch exercise.category {
        case "olympic": return exercise.equipment == "kettlebell" ? .swing : .snatch
        // Counted in reps or held, such as jumping jacks and mountain climbers.
        case "cardio" where exercise.equipment != "battle_rope": return exercise.bodyPart == "core" ? .plank : .run
        default: return nil
        }
    }

    /// What looks different from the rest of its group.
    private static func byName(_ id: String) -> Statue? { id.contains("split-squat") ? .lunge : id.hasSuffix("-dips") ? .dips : nil }

    /// The first that fits, so "upright-row" stands before "row".
    private static let lifts: [(word: String, statue: Statue)] = [
        ("leg-press", .legs), ("leg-curl", .legs), ("leg-extension", .legs), ("wrist-curl", .arms), ("jefferson-curl", .deadlift),
        ("squat", .squat), ("deadlift", .deadlift), ("rdl", .deadlift), ("lunge", .lunge), ("step-up", .lunge), ("hip-thrust", .hipthrust), ("hip-bridge", .hipthrust),
        ("calf-raise", .calves), ("leg-raise", .vsit), ("knee-raise", .vsit), ("l-sit", .vsit), ("v-sit", .vsit), ("toes-to-bar", .vsit),
        ("lateral-raise", .raise), ("front-raise", .raise), ("upright-row", .raise), ("rear-delt-row", .back), ("high-pull", .swing), ("swing", .swing), ("wall-ball", .squat),
        ("floor-press", .bench), ("bench-press", .bench), ("push-up", .pushup), ("svend-press", .chest), ("pallof-press", .core), ("press", .press), ("jerk", .press),
        ("clean", .snatch), ("snatch", .snatch), ("turkish-get-up", .swing),
        ("pull-up", .pullup), ("pulldown", .pullup), ("muscle-up", .pullup), ("rope-climb", .pullup), ("row", .row),
        ("tricep", .triceps), ("skull-crusher", .triceps), ("dips", .dips), ("curl", .curl), ("shoulder-", .shoulders),
        ("crunch", .crunch), ("sit-up", .crunch), ("plank", .plank), ("rollout", .plank), ("pike", .plank),
        ("bear-crawl", .plank), ("inchworm", .plank), ("battle-rope", .victory),
    ]

    private static func byLift(_ name: String) -> Statue? { lifts.first { name.contains($0.word) }?.statue }

    private static func byBody(_ exercise: Exercise) -> Statue {
        switch exercise.bodyPart {
        case "lower_legs": .calves
        case "core" where exercise.kind == .hold: .plank
        default: Statue(BodyRegion(bodyPart: exercise.bodyPart))
        }
    }
}

private extension Exercise {
    /// Yoga, which the dataset files under strength.
    var isPose: Bool { id.hasSuffix("-pose") || id.hasPrefix("warrior-") || ["extended-side-angle", "supported-shoulderstand"].contains(id) }
}

extension Track {
    /// The statue of every trophy of this goal. Only the material changes from one to the next.
    func statue(_ catalog: Catalog) -> Statue {
        switch subject {
        case .training: goal == .streak ? .flame : .victory
        case .region(let region): Statue(region)
        case .equipment(let equipment): Statue(equipment)
        // An exercise the user made and deleted.
        case .exercise(let id): catalog[id].map(Statue.init) ?? .victory
        }
    }
}
