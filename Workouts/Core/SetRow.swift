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

    /// These numbers, with the ones that are missing taken from others.
    func filled(from other: SetValues) -> SetValues {
        var copy = self
        if weight == nil { (copy.weight, copy.weightUnit) = (other.weight, other.weightUnit) }
        if distance == nil { (copy.distance, copy.distanceUnit) = (other.distance, other.distanceUnit) }
        if speed == nil { (copy.speed, copy.speedUnit) = (other.speed, other.speedUnit) }
        copy.reps = reps ?? other.reps
        copy.seconds = seconds ?? other.seconds
        copy.incline = incline ?? other.incline
        copy.level = level ?? other.level
        return copy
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
    /// Kept in the log, but it adds nothing to the totals and cannot be a best.
    var isWarmUp = false
    var values = SetValues()
    var clockStartedAt: Date?
    /// When the row became a set.
    var enteredAt: Date?
}

enum GreyValues {
    static let rowsWhenNeverDone = 3

    /// The rows an exercise starts with: one per set last time, warm-ups too, or three empty ones.
    static func startingRows(last: [SetRow]) -> [SetRow] {
        guard !last.isEmpty else { return (0..<rowsWhenNeverDone).map { _ in SetRow() } }
        return last.enumerated().map { SetRow(sourceIndex: $0, isWarmUp: $1.isWarmUp) }
    }

    /// What each row shows in grey, top to bottom. Last time's numbers, except that a weight the user changed
    /// carries down to the rows after it, and a row with no last time takes the weight of the row above.
    /// A warm-up has a weight of its own: it neither takes one nor passes it on.
    static func placeholders(rows: [SetRow], last: [SetRow], units: UnitPreference) -> [SetValues] {
        var changed: Double?
        var above: Double?
        return rows.map { row in
            var grey = row.sourceIndex.flatMap { last.indices.contains($0) ? last[$0].values.shown(in: units) : nil } ?? SetValues()
            if row.isWarmUp { return grey }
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

    /// Makes a row a warm-up, or a set again. The warm-up comes on top of the sets, so a row is added below for the one it
    /// took, and goes again with it. Last time's numbers stay with the sets, in their order.
    static func toggleWarmUp(_ rows: inout [SetRow], at i: Int, last: [SetRow]) {
        guard rows.indices.contains(i) else { return }
        var sources = rows.filter { !$0.isWarmUp }.map(\.sourceIndex)
        rows[i].isWarmUp.toggle()
        if rows[i].isWarmUp {
            let taken = Set(rows.indices.filter { $0 != i && rows[$0].isWarmUp }.map { rows[$0].sourceIndex })
            rows[i].sourceIndex = last.indices.first { last[$0].isWarmUp && !taken.contains($0) }
            rows.append(SetRow())
        } else if let spare = rows.indices.last(where: { $0 != i && !rows[$0].isWarmUp && rows[$0].values.isEmpty && rows[$0].clockStartedAt == nil }) {
            rows.remove(at: spare)
        }
        for row in rows.indices where !rows[row].isWarmUp { rows[row].sourceIndex = sources.isEmpty ? nil : sources.removeFirst() }
    }
}

extension [SetRow] {
    /// What each row is called: 1, 2, 3 for the sets, and nil for a warm-up.
    var numbers: [Int?] {
        var count = 0
        return map { row in
            if row.isWarmUp { return nil }
            count += 1
            return count
        }
    }
}
