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
    /// The row that became a set while its other numbers are still being filled in. Its rest starts when the user is done with it.
    private var unrested: UUID?

    init(engine: SessionEngine) { self.engine = engine }

    private func exercise(_ id: UUID) -> SessionExercise? { engine.exercises.first { $0.id == id } }

    func open(_ field: SetField, row: UUID, of exercise: SessionExercise) {
        leaveField(for: row)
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
        enter(target, keypad.value, of: exercise, isMidSet: following?.row == target.row)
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
        leaveField(for: nil)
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
        if unrested == row { unrested = nil }
        engine.deleteRow(row, of: exercise)
    }

    /// Keeps what was typed, on the way to a field of this row or, with nil, out of the keypad.
    private func leaveField(for row: UUID?) {
        guard let target, let exercise = exercise(target.exercise) else { return }
        let isMidSet = target.row == row
        if let keypad, keypad.wasTyped {
            enter(target, keypad.value, of: exercise, isMidSet: isMidSet)
        } else if !isMidSet {
            startRest(after: target.row, of: exercise)
        }
    }

    private func enter(_ target: Target, _ value: Double?, of exercise: SessionExercise, isMidSet: Bool) {
        func counts() -> Bool { exercise.rows.first { $0.id == target.row }?.values.counts(as: exercise.kind) == true }
        let counted = counts()
        engine.enter(target.field, value, row: target.row, of: exercise, isMidSet: isMidSet)
        if isMidSet {
            if counts() != counted { unrested = counted ? nil : target.row }
        } else {
            startRest(after: target.row, of: exercise)
        }
    }

    private func startRest(after row: UUID, of exercise: SessionExercise) {
        guard unrested == row else { return }
        unrested = nil
        engine.rest(after: row, of: exercise)
    }

    // MARK: The main button

    /// The one thing to do next. The button at the bottom always does it.
    enum Step: Equatable {
        /// With last time's numbers where nothing was typed.
        case log(row: UUID, SetValues)
        case enter(row: UUID, SetField)
        case startClock(row: UUID)
        case stopClock
        case go(to: UUID)
        case finish
    }

    var step: Step {
        if engine.runningClock != nil { return .stopClock }
        let exercise = engine.current
        if let row = engine.openRow(of: exercise), let i = exercise.rows.firstIndex(where: { $0.id == row.id }) {
            if exercise.kind.isTimed { return .startClock(row: row.id) }
            let filled = row.values.filled(from: engine.placeholders(for: exercise)[i])
            if filled.counts(as: exercise.kind) { return .log(row: row.id, filled) }
            let fields = engine.info(exercise)?.fields ?? [.reps, .weight]
            return .enter(row: row.id, fields.first { row.values.number($0) == nil } ?? fields[0])
        }
        return engine.unfinished.map { .go(to: $0.id) } ?? .finish
    }

    /// Does it, apart from the two that move the screen.
    func perform(_ step: Step) {
        let exercise = engine.current
        switch step {
        case .log(let row, _): engine.logPlaceholder(row: row, of: exercise)
        case .enter(let row, let field): open(field, row: row, of: exercise)
        case .startClock(let row): engine.startClock(row: row, of: exercise)
        case .stopClock: if let clock = engine.runningClock { engine.stopClock(row: clock.row.id, of: clock.exercise) }
        case .go, .finish: break
        }
    }

    /// "Last time 9 × 60"
    var hint: String {
        guard let target, let exercise = exercise(target.exercise), let row = exercise.rows.first(where: { $0.id == target.row }) else { return "" }
        return engine.lastValues(for: row, of: exercise).map {
            String(localized: "Last time \(Format.set($0, kind: exercise.kind, units: engine.units))")
        } ?? ""
    }
}
