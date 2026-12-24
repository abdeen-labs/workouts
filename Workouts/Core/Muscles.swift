// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// The muscles as people name them. Several dataset slugs can share one.
enum MuscleGroup: String, CaseIterable, Codable, Sendable, Identifiable {
    case chest, frontDelts, sideDelts, rearDelts, rotatorCuff, lats, rhomboids, traps, lowerBack
    case biceps, triceps, forearms, core, obliques, serratus
    case glutes, quads, hamstrings, adductors, abductors, hipFlexors, calves, shins

    var id: String { rawValue }

    init?(slug: String) {
        switch slug {
        case "pectoralis_major": self = .chest
        case "anterior_deltoid": self = .frontDelts
        case "lateral_deltoid": self = .sideDelts
        case "posterior_deltoid": self = .rearDelts
        case "infraspinatus_teres_minor", "supraspinatus", "subscapularis": self = .rotatorCuff
        case "latissimus_dorsi": self = .lats
        case "rhomboids": self = .rhomboids
        case "trapezius": self = .traps
        case "erector_spinae", "quadratus_lumborum": self = .lowerBack
        case "biceps_brachii", "brachialis": self = .biceps
        case "triceps_brachii": self = .triceps
        case "forearm_flexors", "forearm_extensors", "brachioradialis", "forearms": self = .forearms
        case "rectus_abdominis", "transverse_abdominis": self = .core
        case "obliques": self = .obliques
        case "serratus_anterior": self = .serratus
        case "gluteus_maximus", "gluteus_medius": self = .glutes
        case "quadriceps": self = .quads
        case "hamstrings": self = .hamstrings
        case "adductors": self = .adductors
        case "abductors": self = .abductors
        case "hip_flexors": self = .hipFlexors
        case "gastrocnemius", "soleus": self = .calves
        case "tibialis_anterior": self = .shins
        default: return nil
        }
    }

    var name: String {
        switch self {
        case .chest: String(localized: "Chest")
        case .frontDelts: String(localized: "Front delts")
        case .sideDelts: String(localized: "Side delts")
        case .rearDelts: String(localized: "Rear delts")
        case .rotatorCuff: String(localized: "Rotator cuff")
        case .lats: String(localized: "Lats")
        case .rhomboids: String(localized: "Rhomboids")
        case .traps: String(localized: "Traps")
        case .lowerBack: String(localized: "Lower back")
        case .biceps: String(localized: "Biceps")
        case .triceps: String(localized: "Triceps")
        case .forearms: String(localized: "Forearms")
        case .core: String(localized: "Core")
        case .obliques: String(localized: "Obliques")
        case .serratus: String(localized: "Serratus")
        case .glutes: String(localized: "Glutes")
        case .quads: String(localized: "Quads")
        case .hamstrings: String(localized: "Hamstrings")
        case .adductors: String(localized: "Adductors")
        case .abductors: String(localized: "Abductors")
        case .hipFlexors: String(localized: "Hip flexors")
        case .calves: String(localized: "Calves")
        case .shins: String(localized: "Shins")
        }
    }

    var isBelowHips: Bool {
        switch self {
        case .glutes, .quads, .hamstrings, .adductors, .abductors, .hipFlexors, .calves, .shins: true
        default: false
        }
    }

    /// "Lats, rhomboids": first one capitalized, duplicates folded.
    static func list(_ slugs: [String], capitalized: Bool = true) -> String {
        var seen: [MuscleGroup] = []
        for group in slugs.compactMap(MuscleGroup.init(slug:)) where !seen.contains(group) { seen.append(group) }
        return seen.enumerated()
            .map { $0.offset == 0 && capitalized ? $0.element.name : $0.element.name.lowercased() }
            .joined(separator: ", ")
    }
}

/// The regions weekly volume is compared by.
enum BodyRegion: String, CaseIterable, Sendable {
    case lowerBody, back, chest, shoulders, arms, core, fullBody

    init(bodyPart: String) {
        switch bodyPart {
        case "upper_legs", "lower_legs": self = .lowerBody
        case "back": self = .back
        case "chest": self = .chest
        case "shoulders": self = .shoulders
        case "upper_arms", "lower_arms": self = .arms
        case "core": self = .core
        default: self = .fullBody
        }
    }

    var name: String {
        switch self {
        case .lowerBody: String(localized: "Lower body")
        case .back: String(localized: "Back")
        case .chest: String(localized: "Chest")
        case .shoulders: String(localized: "Shoulders")
        case .arms: String(localized: "Arms")
        case .core: String(localized: "Core")
        case .fullBody: String(localized: "Full body")
        }
    }
}

/// Which muscles a list of exercises lights, and how brightly.
enum MuscleLight {
    static let primary = 1.0
    static let secondary = 0.45

    /// Cardio lights its muscles only when there is nothing else to show: a warm-up walk does not make an
    /// upper-body day a leg day.
    static func counted(_ exercises: [Exercise]) -> [Exercise] {
        let strength = exercises.filter { $0.kind != .cardio }
        return strength.isEmpty ? exercises : strength
    }

    static func intensities(for exercises: [Exercise]) -> [String: Double] {
        var result: [String: Double] = [:]
        for exercise in counted(exercises) {
            for slug in exercise.secondaryMuscles { result[slug] = max(result[slug] ?? 0, secondary) }
            for slug in exercise.primaryMuscles { result[slug] = primary }
        }
        return result
    }
}
