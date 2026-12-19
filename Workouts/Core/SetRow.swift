// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// The numbers of one row. Each one keeps the unit it was entered in.
struct SetValues: Codable, Sendable, Equatable {
    var weight: Double?
    var weightUnit: WeightUnit?
    var reps: Int?
    var seconds: Int?
    var distance: Double?
    var distanceUnit: DistanceUnit?
    var incline: Double?
    var speed: Double?
    /// `mi` means mph and `km` means km/h.
    var speedUnit: DistanceUnit?
    var level: Double?

    var isEmpty: Bool {
        weight == nil && reps == nil && seconds == nil && distance == nil && incline == nil && speed == nil && level == nil
    }

    func number(_ field: SetField) -> Double? {
        switch field {
        case .weight: weight
        case .reps: reps.map(Double.init)
        case .time: seconds.map(Double.init)
        case .distance: distance
        case .incline: incline
        case .speed: speed
        case .level: level
        }
    }

    /// Writes one number in the given unit, leaving every other number and its unit alone.
    mutating func set(_ field: SetField, to value: Double?, units: UnitPreference, kind: ExerciseKind) {
        switch field {
        case .weight:
            weight = value
            weightUnit = value == nil ? nil : units.weight
        case .reps: reps = value.map { Int($0) }
        case .time: seconds = value.map { Int($0) }
        case .distance:
            distance = value
            distanceUnit = value == nil ? nil : (kind == .carry ? units.distance.short : units.distance)
        case .incline: incline = value
        case .speed:
            speed = value
            speedUnit = value == nil ? nil : units.distance
        case .level: level = value
        }
    }

    /// Whether a row with these numbers is a set. This is the only definition of "counts" in the app.
    func counts(as kind: ExerciseKind) -> Bool {
        switch kind {
        case .weighted: weight != nil && (reps ?? 0) > 0
        case .bodyweight, .repsOnly: (reps ?? 0) > 0
        case .hold, .cardio: (seconds ?? 0) > 0
        case .carry: weight != nil && (distance ?? 0) > 0
        }
    }

    /// The same numbers in the units now in use, for grey placeholders only.
    func shown(in units: UnitPreference) -> SetValues {
        var copy = self
        if let weight, let weightUnit, weightUnit != units.weight {
            copy.weight = units.weight.converting(weight, from: weightUnit)
            copy.weightUnit = units.weight
        }
        if let distance, let distanceUnit {
            let target = distanceUnit.isShort ? units.distance.short : units.distance
            copy.distance = target.converting(distance, from: distanceUnit)
            copy.distanceUnit = target
        }
        if let speed, let speedUnit, speedUnit != units.distance {
            copy.speed = (speed * speedUnit.meters / units.distance.meters * 10).rounded() / 10
            copy.speedUnit = units.distance
        }
        return copy
    }
}

/// One row of an exercise in a session. `values` holds only what the user entered: an untouched row is empty, and
/// the grey numbers it shows are worked out from last time and never stored here.
struct SetRow: Codable, Sendable, Equatable, Identifiable {
    var id = UUID()
    /// Which of last time's rows this one shows in grey. Nil for rows the user added.
    var sourceIndex: Int?
    var values = SetValues()
    var clockStartedAt: Date?
    /// When the row became a set.
    var enteredAt: Date?
}

enum GreyValues {
    static let rowsWhenNeverDone = 3

    /// The rows an exercise starts with: one per set last time, or three empty ones.
    static func startingRows(last: [SetValues]) -> [SetRow] {
        let count = last.isEmpty ? rowsWhenNeverDone : last.count
        return (0..<count).map { SetRow(sourceIndex: last.isEmpty ? nil : $0) }
    }

    /// What each row shows in grey, top to bottom. Last time's numbers, except that a weight the user changed
    /// carries down to the rows after it, and a row with no last time takes the weight of the row above.
    static func placeholders(rows: [SetRow], last: [SetValues], units: UnitPreference) -> [SetValues] {
        var changed: Double?
        var above: Double?
        return rows.map { row in
            var grey = row.sourceIndex.flatMap { last.indices.contains($0) ? last[$0].shown(in: units) : nil } ?? SetValues()
            if let weight = changed ?? (row.sourceIndex == nil ? above : nil) {
                grey.weight = weight
                grey.weightUnit = units.weight
            }
            if let entered = row.values.weight {
                if entered != grey.weight { changed = entered }
                above = entered
            } else {
                above = grey.weight
            }
            return grey
        }
    }
}
