// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

enum WeightUnit: String, Codable, Sendable, CaseIterable {
    case lb, kg

    static let kgPerLb = 0.45359237

    func toKg(_ value: Double) -> Double { self == .kg ? value : value * Self.kgPerLb }
    func fromKg(_ value: Double) -> Double { self == .kg ? value : value / Self.kgPerLb }

    /// The keypad's step keys.
    var step: Double { self == .kg ? 2.5 : 5 }

    /// For showing a number in the other unit. Never written back over what the user entered.
    func converting(_ value: Double, from unit: WeightUnit) -> Double {
        guard unit != self else { return value }
        let exact = fromKg(unit.toKg(value))
        return self == .kg ? (exact * 2).rounded() / 2 : exact.rounded()
    }
}

enum DistanceUnit: String, Codable, Sendable, CaseIterable {
    case mi, km, ft, m

    var meters: Double {
        switch self {
        case .mi: 1609.344
        case .km: 1000
        case .ft: 0.3048
        case .m: 1
        }
    }

    /// Carries are walked in feet or meters, not miles or kilometers.
    var short: DistanceUnit {
        switch self {
        case .mi, .ft: .ft
        case .km, .m: .m
        }
    }

    var isShort: Bool { self == .ft || self == .m }

    func toMeters(_ value: Double) -> Double { value * meters }

    func converting(_ value: Double, from unit: DistanceUnit) -> Double {
        guard unit != self else { return value }
        let exact = value * unit.meters / meters
        return isShort ? exact.rounded() : (exact * 100).rounded() / 100
    }
}

/// What the user picked in Settings.
struct UnitPreference: Codable, Sendable, Equatable {
    var weight: WeightUnit
    var distance: DistanceUnit

    static func standard(for locale: Locale = .current) -> UnitPreference {
        switch locale.measurementSystem {
        case .us: UnitPreference(weight: .lb, distance: .mi)
        case .uk: UnitPreference(weight: .kg, distance: .mi)
        default: UnitPreference(weight: .kg, distance: .km)
        }
    }
}
