// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What a trophy is made of, from the first one to the best.
enum TrophyMaterial: Int, CaseIterable, Sendable, Comparable {
    case copper, iron, bronze, silver, gold, diamond, emerald, ruby, amethyst, opal

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// The material of a step, counted from 1. Every goal has one step for each.
    init(step: Int) { self = Self.allCases[min(max(step, 1), Self.allCases.count) - 1] }
}

/// Who or what stands on a trophy. The pictures are named after these; see scripts/trophies.
enum Statue: String, CaseIterable, Sendable {
    case chest, back, shoulders, arms, core, legs, calves
    case barbell, dumbbell, kettlebell, cable, machine, handstand
    case victory, flame
    case bench, pushup, squat, deadlift, press, snatch, pullup, row, pulldown, curl, raise, triceps, dips, lunge, plank, crunch, legraise, hipthrust, swing
    case run, carry, stretch

    /// How much of the picture's height it needs. The rest above it is empty, so that every plinth is as large as the others.
    var height: Double {
        switch self {
        case .plank: 0.62
        case .barbell, .dumbbell: 0.7
        case .raise: 0.76
        case .pushup: 0.8
        case .legraise: 0.87
        case .crunch: 0.9
        case .hipthrust: 0.92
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
}

extension Track {
    /// The statue of every trophy of this goal. Only the material changes from one to the next.
    var statue: Statue {
        switch subject {
        case .training: goal == .streak ? .flame : .victory
        case .lift(let lift): lift.statue
        case .region(let region): Statue(region)
        case .equipment(let equipment): Statue(equipment)
        }
    }
}
