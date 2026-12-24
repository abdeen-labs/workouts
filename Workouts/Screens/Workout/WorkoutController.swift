// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Observation

/// What the workout screen is doing with the keypad, on top of the saved session. Nothing typed here counts until it
/// is entered.
@MainActor @Observable
final class WorkoutController {
    struct Target: Equatable { let exercise: UUID; let row: UUID; let field: SetField }

    let engine: SessionEngine
    private(set) var target: Target?
    private(set) var keypad: Keypad?
    /// The row being filled in, when it was not a set yet. Correcting an old one does not pass the turn on.
    private var newRow: UUID?

    init(engine: SessionEngine) { self.engine = engine }

    private func exercise(_ id: UUID) -> SessionExercise? { engine.exercises.first { $0.id == id } }

    func open(_ field: SetField, row: UUID, of exercise: SessionExercise) {
        commitTyped()
        guard let i = exercise.rows.firstIndex(where: { $0.id == row }) else { return }
        if newRow != row { newRow = exercise.rows[i].values.counts(as: exercise.kind) ? nil : row }
        let entered = exercise.rows[i].values.number(field)
        let grey = engine.placeholders(for: exercise)[i].number(field)
        // A bodyweight set starts from no added weight rather than from nothing.
        let fallback: Double? = field == .weight && exercise.kind == .bodyweight ? 0 : nil
        target = Target(exercise: exercise.id, row: row, field: field)
        keypad = Keypad(field: field, loaded: entered ?? grey ?? fallback, weightUnit: engine.units.weight,
                        allowsNegative: exercise.kind == .bodyweight)
    }

    func press(_ change: (inout Keypad) -> Void) {
        guard var pad = keypad else { return }
        change(&pad)
        keypad = pad
    }

    /// Enters what is shown and moves on: the next field of the row, then the next row, which in a superset is one of the
    /// next exercise. Closes after the last.
    func next() {
        guard let target, let keypad, let exercise = exercise(target.exercise) else { return close() }
        let following = following(target, in: exercise)
        engine.enter(target.field, keypad.value, row: target.row, of: exercise)
        self.target = nil
        self.keypad = nil
        if isTurn(target, in: exercise), exercise.rows.first(where: { $0.id == target.row })?.values.counts(as: exercise.kind) == true {
            engine.moveOn(after: target.row, of: exercise)
        }
        guard let following, let next = self.exercise(following.exercise), next.id == engine.current.id else { return }
        open(following.field, row: following.row, of: next)
    }

    /// Whether this is the last number of a new set.
    private func isTurn(_ target: Target, in exercise: SessionExercise) -> Bool {
        newRow == target.row && engine.info(exercise)?.fields.last == target.field
    }

    var isLast: Bool {
        guard let target, let exercise = exercise(target.exercise) else { return true }
        return following(target, in: exercise) == nil
    }

    private func following(_ target: Target, in exercise: SessionExercise) -> Target? {
        guard let fields = engine.info(exercise)?.fields, let f = fields.firstIndex(of: target.field),
              let r = exercise.rows.firstIndex(where: { $0.id == target.row }) else { return nil }
        if f + 1 < fields.count { return Target(exercise: target.exercise, row: target.row, field: fields[f + 1]) }
        if isTurn(target, in: exercise), let next = engine.turn(after: target.row, of: exercise).next {
            guard !next.kind.isTimed, let field = engine.info(next)?.fields.first, let row = engine.openRow(of: next) else { return nil }
            return Target(exercise: next.id, row: row.id, field: field)
        }
        guard r + 1 < exercise.rows.count else { return nil }
        // A segment or hold is started, not typed, so finishing one does not open the next.
        if exercise.kind.isTimed { return nil }
        return Target(exercise: target.exercise, row: exercise.rows[r + 1].id, field: fields[0])
    }

    /// Closing without Next keeps what the user typed and leaves an untouched grey value grey.
    func close() {
        commitTyped()
        target = nil
        keypad = nil
    }

    /// Another exercise is in front. Its own keypad stays.
    func leave() { if target?.exercise != engine.current.id { close() } }

    /// A deleted row takes whatever was being typed into it along.
    func deleteRow(_ row: UUID, of exercise: SessionExercise) {
        if target?.row == row {
            target = nil
            keypad = nil
        }
        engine.deleteRow(row, of: exercise)
    }

    private func commitTyped() {
        guard let target, let keypad, keypad.wasTyped, let exercise = exercise(target.exercise) else { return }
        engine.enter(target.field, keypad.value, row: target.row, of: exercise)
    }

    /// "Set 2 · last time 60 × 9 · Next keeps 60"
    var hint: String {
        guard let target, let keypad, let exercise = exercise(target.exercise),
              let i = exercise.rows.firstIndex(where: { $0.id == target.row }) else { return "" }
        let number = exercise.rows.spokenNumber(i, exercise.kind)
        let last = engine.lastValues(for: exercise.rows[i], of: exercise).map {
            String(localized: "last time \(Format.set($0, kind: exercise.kind, units: engine.units))")
        }
        let keeps = keypad.isFresh && keypad.value != nil && !keypad.display.isEmpty
            ? String(localized: "Next keeps \(keypad.display)") : nil
        return [number, last, isLast && keeps != nil ? String(localized: "Done keeps \(keypad.display)") : keeps].compactMap { $0 }
            .joined(separator: " · ")
    }
}
