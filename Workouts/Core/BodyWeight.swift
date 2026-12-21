// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What the user weighed, and when.
struct BodyMass: Sendable, Equatable {
    var kg: Double
    var day: DayKey

    /// "172.4 lb"
    func text(_ unit: WeightUnit) -> String { "\(Format.plain((unit.fromKg(kg) * 10).rounded() / 10)) \(unit.rawValue)" }
}

/// Everything the user weighed in Apple Health, one weight a day: the last one of that day.
struct BodyWeights: Sendable, Equatable {
    /// Oldest first.
    private(set) var days: [BodyMass] = []

    /// In any order.
    init(_ weights: [BodyMass] = []) {
        var last: [DayKey: BodyMass] = [:]
        for weight in weights { last[weight.day] = weight }
        days = last.values.sorted { $0.day < $1.day }
    }

    var newest: BodyMass? { days.last }

    /// What the user weighed on a day: the last weight on or before it, or else the first one after it.
    func kg(on day: DayKey) -> Double? { (days.last { $0.day <= day } ?? days.first)?.kg }
}
