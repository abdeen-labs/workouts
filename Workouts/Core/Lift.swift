// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// A kind of lift that has trophies. Every row is one, whatever it is done with, because a trophy shows the lift and not one exercise.
/// An exercise that plainly is none of these has no trophies of its own: a statue that does not show it would be for something else. Its sets
/// still count for its part of the body and for what it is done with.
enum Lift: String, CaseIterable, Sendable {
    case bench, squat, deadlift, press, row, pulldown, olympic, hipThrust, swing
    case curl, triceps, raise, lunge, calfRaise
    case pullUp, dips, pushUp, crunch, legRaise, plank
    case run, carry, stretch

    var statue: Statue {
        switch self {
        case .bench: .bench
        case .squat: .squat
        case .deadlift: .deadlift
        case .press: .press
        case .row: .row
        case .pulldown: .pulldown
        case .olympic: .snatch
        case .hipThrust: .hipthrust
        case .swing: .swing
        case .curl: .curl
        case .triceps: .triceps
        case .raise: .raise
        case .lunge: .lunge
        case .calfRaise: .calves
        case .pullUp: .pullup
        case .dips: .dips
        case .pushUp: .pushup
        case .crunch: .crunch
        case .legRaise: .legraise
        case .plank: .plank
        case .run: .run
        case .carry: .carry
        case .stretch: .stretch
        }
    }

    var name: String {
        switch self {
        case .bench: String(localized: "Bench presses")
        case .squat: String(localized: "Squats")
        case .deadlift: String(localized: "Deadlifts")
        case .press: String(localized: "Overhead presses")
        case .row: String(localized: "Rows")
        case .pulldown: String(localized: "Lat pulldowns")
        case .olympic: String(localized: "Olympic lifts")
        case .hipThrust: String(localized: "Hip thrusts")
        case .swing: String(localized: "Kettlebell swings")
        case .curl: String(localized: "Curls")
        case .triceps: String(localized: "Triceps extensions")
        case .raise: String(localized: "Shoulder raises")
        case .lunge: String(localized: "Lunges")
        case .calfRaise: String(localized: "Calf raises")
        case .pullUp: String(localized: "Pull-ups")
        case .dips: String(localized: "Dips")
        case .pushUp: String(localized: "Push-ups")
        case .crunch: String(localized: "Crunches")
        case .legRaise: String(localized: "Leg raises")
        case .plank: String(localized: "Planks")
        case .run: String(localized: "Running")
        case .carry: String(localized: "Carries")
        case .stretch: String(localized: "Stretching")
        }
    }

    /// What it has trophies for: the most in one set, and how much was done in all.
    var goals: [Goal] {
        switch self {
        case .bench, .squat, .deadlift, .press, .row, .pulldown, .olympic, .hipThrust, .swing, .curl, .triceps, .raise, .lunge, .calfRaise: [.weight, .sets]
        case .stretch: [.sets]
        case .pullUp, .dips: [.reps, .weight, .totalReps]
        case .pushUp: [.reps, .totalReps]
        case .crunch: [.totalReps]
        case .legRaise: [.time, .totalReps]
        case .plank: [.time, .sets]
        case .run: [.time, .distance]
        case .carry: [.weight, .distance]
        }
    }

    /// The body hangs from the arms or rests on them, which is harder than on the floor.
    var isOnBars: Bool { [.pullUp, .dips, .legRaise].contains(self) }

    /// The body is what is lifted, so a weight is what was added to it.
    var addsWeight: Bool { [.pullUp, .dips].contains(self) }

    /// Whether the weight is what one hand holds, as people say it of a carry. Everywhere else two dumbbells are one weight, so that they
    /// compare with a bar.
    var countsOneHand: Bool { self == .carry }

    /// Whether the sets of an exercise count for a goal. All of them count for how much was done, and for the most weight, whatever it is
    /// lifted with. Weight that is added to the body, reps in a set and time are for the lift as its statue shows it.
    func counts(_ goal: Goal, of exercise: Exercise) -> Bool {
        guard goals.contains(goal) else { return false }
        return switch goal {
        case .sets, .totalReps, .distance: true
        case .weight:
            switch self {
            case .pullUp, .dips: exercise.kind == .bodyweight && exercise.isOnBars
            // The others are bands and holds, which have no weight to enter.
            default: [.weighted, .bodyweight, .carry].contains(exercise.kind)
            }
        case .reps: exercise.kind == .bodyweight && (self == .pushUp || exercise.isOnBars)
        case .time: exercise.kind == (self == .run ? .cardio : .hold)
        case .volume, .workouts, .streak: false
        }
    }

    // MARK: Which lift an exercise is

    init?(_ exercise: Exercise) {
        let words = exercise.words
        if exercise.isStretch || exercise.isPose {
            self = .stretch
        } else if exercise.kind == .carry {
            // A sled is pushed.
            guard exercise.equipment != "sled" else { return nil }
            self = .carry
        } else if exercise.kind == .cardio {
            guard words.contains(where: ["run", "runs", "running", "jog", "jogging", "sprint", "sprints"].contains) else { return nil }
            self = .run
        } else if let lift = Self.phrases.first(where: { Self.has($0.phrase, in: words) })?.lift {
            self = lift
        } else {
            return nil
        }
    }

    /// The first that is in the name decides, so "leg curl" stands before "curl". Nil is no lift of these.
    private static let phrases: [(phrase: String, lift: Lift?)] = [
        // Another lift than the one in their name, or two in one.
        ("assisted", nil), ("scapular", nil), ("negative", nil), ("straight-arm-pulldown", nil), ("rope-climb", nil),
        ("leg-press", nil), ("leg-curl", nil), ("hamstring-curl", nil), ("nordic", nil), ("banded-standing-curl", nil), ("wrist-curl", nil),
        ("jefferson-curl", nil), ("upright-row", nil), ("svend-press", nil), ("pallof-press", nil), ("good-morning", nil), ("pull-through", nil),
        ("rack-pull", nil), ("step-up", nil), ("wall-ball", nil), ("turkish-get-up", nil), ("windmill", nil), ("high-pull", nil),
        ("leg-swing", nil), ("tibialis-raise", nil), ("crescent", nil), ("mountain-climber", nil), ("thruster", nil), ("curl-and-press", nil),
        ("bridge-press", nil),
        // Holding still in the middle of a lift is not the lift, except where holding is all there is to it.
        ("plank", .plank), ("hold", nil),
        ("split-squat", .lunge), ("bulgarian", .lunge), ("lunge", .lunge),
        ("calf-raise", .calfRaise), ("squat", .squat), ("deadlift", .deadlift), ("rdl", .deadlift),
        ("hip-thrust", .hipThrust), ("glute-bridge", .hipThrust), ("hip-bridge", .hipThrust), ("glute-drive", .hipThrust),
        ("leg-raise", .legRaise), ("knee-raise", .legRaise), ("l-sit", .legRaise), ("v-sit", .legRaise), ("v-up", .legRaise),
        ("toes-to-bar", .legRaise), ("flutter-kick", .legRaise), ("scissor-kick", .legRaise),
        ("lateral-raise", .raise), ("front-raise", .raise),
        ("clean", .olympic), ("snatch", .olympic), ("jerk", .olympic), ("swing", .swing),
        ("bench-press", .bench), ("floor-press", .bench), ("chest-press", .bench), ("incline-bench", .bench), ("incline-press", .bench),
        ("decline-press", .bench), ("incline-db-press", .bench), ("floor-ez-bar-press", .bench), ("spoto-press", .bench),
        ("push-up", .pushUp), ("pushup", .pushUp),
        // "Press" alone could be either one.
        ("ohp", .press), ("overhead-press", .press), ("shoulder-press", .press), ("push-press", .press), ("military-press", .press),
        ("strict-press", .press), ("arnold-press", .press), ("neck-press", .press), ("landmine-press", .press), ("bottoms-up-press", .press),
        ("seated-db-press", .press),
        ("pull-up", .pullUp), ("pullup", .pullUp), ("chin-up", .pullUp), ("chinup", .pullUp), ("muscle-up", .pullUp),
        ("row", .row), ("bench-pull", .row), ("pulldown", .pulldown), ("pull-down", .pulldown), ("dip", .dips),
        ("tricep", .triceps), ("skull-crusher", .triceps), ("overhead-extension", .triceps), ("curl", .curl),
        ("crunch", .crunch), ("sit-up", .crunch), ("situp", .crunch),
    ]

    /// Whole words, one after the other, with or without a plural: "row" is not in "throw".
    private static func has(_ phrase: String, in words: [String]) -> Bool {
        let parts = phrase.split(separator: "-").map(String.init)
        guard words.count >= parts.count else { return false }
        return (0...words.count - parts.count).contains { start in
            parts.indices.allSatisfy { [parts[$0], parts[$0] + "s", parts[$0] + "es"].contains(words[start + $0]) }
        }
    }
}

private extension Exercise {
    /// The words of its name. The dataset's IDs are its English names, and one the user made only has the name.
    var words: [String] {
        (isOwn ? name.lowercased() : id).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Yoga, which the dataset files under strength.
    var isPose: Bool { id.hasSuffix("-pose") || id.hasPrefix("warrior-") || ["extended-side-angle", "supported-shoulderstand"].contains(id) }

    var isOnBars: Bool { ["pull_up_bar", "dip_station", "rings"].contains(equipment) }
}
