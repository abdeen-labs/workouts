// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// One record of the RepDB dataset, with only the fields the app uses.
struct ExerciseRecord: Decodable, Sendable {
    struct Images: Decodable, Sendable {
        struct Flat: Decodable, Sendable {
            let start: String?
            let peak: String?
            let main: String?
        }
        let flat: Flat?
    }

    let id: String
    let name_en: String
    let name_de: String?
    let name_es: String?
    let instructions_en: [String]
    let instructions_de: [String]?
    let instructions_es: [String]?
    let category: String
    let force_type: String
    let mechanic: String
    let equipment: String?
    let body_part: String
    let primary_muscles: [String]?
    let secondary_muscles: [String]?
    let tags: [String]?
    let variation_group: String?
    let met: Double
    let is_unilateral: Bool
    let is_bodyweight: Bool
    let images: Images
}

/// What a row of an exercise holds, and therefore when it counts.
enum ExerciseKind: String, Codable, Sendable, CaseIterable {
    case weighted, bodyweight, repsOnly, hold, cardio, carry

    /// Rows with a clock: tapping one starts it and Stop enters the time.
    var isTimed: Bool { self == .hold || self == .cardio }
}

struct ExerciseOverride: Codable, Sendable {
    var kind: ExerciseKind?
    var implements: Int?
    /// What else people call it.
    var names: [String]?
}

struct Exercise: Identifiable, Sendable, Hashable {
    let id: String
    let name: String
    let instructions: [String]
    let category: String
    let forceType: String
    let mechanic: String
    let equipment: String?
    let bodyPart: String
    let primaryMuscles: [String]
    let secondaryMuscles: [String]
    let variationGroup: String?
    let met: Double
    let isPerSide: Bool
    let kind: ExerciseKind
    /// How many dumbbells, kettlebells or bells the entered weight refers to.
    let implements: Int
    let flatStart: String?
    let flatPeak: String?
    let flatMain: String?
    /// What else people call it.
    let otherNames: [String]
    /// The user made it.
    let isOwn: Bool
    let searchText: SearchText

    static func == (a: Exercise, b: Exercise) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    init(_ record: ExerciseRecord, override: ExerciseOverride?, language: String) {
        id = record.id
        switch language {
        case "de":
            name = record.name_de ?? record.name_en
            instructions = record.instructions_de ?? record.instructions_en
        case "es":
            name = record.name_es ?? record.name_en
            instructions = record.instructions_es ?? record.instructions_en
        default:
            name = record.name_en
            instructions = record.instructions_en
        }
        category = record.category
        forceType = record.force_type
        mechanic = record.mechanic
        equipment = record.equipment
        bodyPart = record.body_part
        primaryMuscles = record.primary_muscles ?? []
        secondaryMuscles = record.secondary_muscles ?? []
        variationGroup = record.variation_group
        met = record.met
        isPerSide = record.is_unilateral
        kind = ExerciseRules.kind(of: record, override: override)
        implements = ExerciseRules.implements(of: record, override: override)
        flatStart = record.images.flat?.start
        flatPeak = record.images.flat?.peak
        flatMain = record.images.flat?.main
        otherNames = override?.names ?? []
        isOwn = false
        searchText = SearchText([name] + otherNames)
    }

    /// One the user made. It has no instructions and no pictures.
    init(id: String, name: String, category: String, equipment: String?, bodyPart: String, primaryMuscles: [String],
         secondaryMuscles: [String], met: Double, isPerSide: Bool, kind: ExerciseKind, implements: Int) {
        self.id = id
        self.name = name
        self.category = category
        self.equipment = equipment
        self.bodyPart = bodyPart
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
        self.met = met
        self.isPerSide = isPerSide
        self.kind = kind
        self.implements = implements
        instructions = []
        forceType = ""
        mechanic = ""
        variationGroup = nil
        flatStart = nil
        flatPeak = nil
        flatMain = nil
        otherNames = []
        isOwn = true
        searchText = SearchText([name])
    }

    var isStretch: Bool { category == "stretching" }

    /// A hold done with equipment you can read a weight off gets a weight column; a plank does not.
    var holdTakesWeight: Bool {
        guard kind == .hold, let equipment else { return false }
        return ["barbell", "dumbbell", "kettlebell", "ez_bar", "plates", "cable", "sandbag", "trap_bar", "smith_machine"]
            .contains(equipment)
    }

    /// The fields of one row, in the order Next visits them.
    var fields: [SetField] { fields(as: kind) }

    /// For a set logged before the exercise's type was changed by an update.
    func fields(as kind: ExerciseKind) -> [SetField] {
        switch kind {
        case .weighted, .bodyweight: [.weight, .reps]
        case .repsOnly: [.reps]
        case .hold: holdTakesWeight ? [.weight, .time] : [.time]
        case .carry: [.weight, .distance]
        case .cardio:
            switch equipment {
            case "treadmill": [.time, .distance, .incline, .speed]
            case "stationary_bike", "air_bike", "elliptical", "stair_climber": [.time, .distance, .level]
            default: [.time, .distance]
            }
        }
    }
}

enum SetField: String, Codable, Sendable, Hashable {
    case weight, reps, time, distance, incline, speed, level
}

/// The kinds of equipment people train with most. Small gear such as bands and balls belongs to none.
enum EquipmentGroup: String, CaseIterable, Sendable {
    case barbell, dumbbell, kettlebell, cable, machine, bodyweight

    init?(slug: String?) {
        switch slug {
        case "barbell", "ez_bar", "trap_bar": self = .barbell
        case "dumbbell": self = .dumbbell
        case "kettlebell": self = .kettlebell
        case "cable": self = .cable
        case "leg_press", "hack_squat", "leg_curl", "leg_extension", "pec_deck": self = .machine
        case nil, Exercise.noEquipment, "pull_up_bar", "dip_station", "rings", "suspension_trainer": self = .bodyweight
        // The dataset names every machine there is.
        case let slug?:
            guard slug.hasSuffix("machine") else { return nil }
            self = .machine
        }
    }

    var name: String {
        switch self {
        case .barbell: String(localized: "Barbells")
        case .dumbbell: String(localized: "Dumbbells")
        case .kettlebell: String(localized: "Kettlebells")
        case .cable: String(localized: "Cables")
        case .machine: String(localized: "Machines")
        case .bodyweight: String(localized: "Bodyweight")
        }
    }
}

/// The derivation rules, in one place, as pure functions.
enum ExerciseRules {
    static let bandEquipment: Set<String> = ["resistance_band", "loop_band"]

    static func kind(of record: ExerciseRecord, override: ExerciseOverride?) -> ExerciseKind {
        if let kind = override?.kind { return kind }
        if record.category == "cardio" { return .cardio }
        if record.force_type == "static" { return .hold }
        if record.category == "stretching" { return .repsOnly }
        if let equipment = record.equipment, bandEquipment.contains(equipment) { return .repsOnly }
        if record.is_bodyweight || record.category == "plyometrics" || record.tags?.contains("calisthenics") == true {
            return .bodyweight
        }
        return .weighted
    }

    static func implements(of record: ExerciseRecord, override: ExerciseOverride?) -> Int {
        if let count = override?.implements { return count }
        switch record.equipment {
        case "dumbbell": return record.is_unilateral ? 1 : 2
        case "kettlebell": return record.name_en.localizedCaseInsensitiveContains("double") ? 2 : 1
        default: return 1
        }
    }
}
