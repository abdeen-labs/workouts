// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Observation
import SwiftData

/// The running workout. Every change is saved before the call returns, and everything on screen is derived from
/// what was saved, so a relaunch comes back to exactly the same place.
@MainActor @Observable
final class SessionEngine {
    @ObservationIgnored let library: Library
    @ObservationIgnored let units: UnitPreference
    let session: Session
    private(set) var exercises: [SessionExercise]
    private(set) var rest: RestTimer
    /// Called after each change, for the notification and the Live Activity.
    @ObservationIgnored var onChange: (() -> Void)?

    private var now: Date { library.now() }

    init(session: Session, library: Library, units: UnitPreference) {
        self.session = session
        self.library = library
        self.units = units
        exercises = session.ordered
        rest = session.rest
    }

    static func start(_ workout: Workout, plan: PlanItem?, library: Library, units: UnitPreference) -> SessionEngine? {
        guard library.active == nil else { return nil }
        if let plan { guard DayRules.canStart(plan.day, today: library.today) else { return nil } }
        let known = workout.exerciseIDs.compactMap { library.catalog[$0] }
        guard !known.isEmpty else { return nil }
        let session = Session(workoutID: workout.id, planItemID: plan?.id, name: workout.name,
                              exerciseIDs: workout.exerciseIDs, startedAt: library.now())
        library.context.insert(session)
        for (order, exercise) in known.enumerated() {
            let item = SessionExercise(exercise: exercise, order: order,
                                       rows: GreyValues.startingRows(last: library.history.lastSets(for: exercise.id)))
            library.context.insert(item)
            item.session = session
        }
        session.currentExerciseID = session.ordered.first?.id
        session.rest = RestTimer(length: library.restLength(for: known[0].id))
        library.save()
        library.reload()
        return SessionEngine(session: session, library: library, units: units)
    }

    private func saved() {
        session.rest = rest
        library.save()
        onChange?()
    }

    // MARK: Reading

    var currentIndex: Int { exercises.firstIndex { $0.id == session.currentExerciseID } ?? 0 }
    var current: SessionExercise { exercises[currentIndex] }
    var next: SessionExercise? { exercises.indices.contains(currentIndex + 1) ? exercises[currentIndex + 1] : nil }

    func info(_ exercise: SessionExercise) -> Exercise? { library.catalog[exercise.exerciseID] }

    func placeholders(for exercise: SessionExercise) -> [SetValues] {
        GreyValues.placeholders(rows: exercise.rows, last: library.history.lastSets(for: exercise.exerciseID), units: units)
    }

    /// Last time's numbers for one row, untouched by anything entered since.
    func lastValues(for row: SetRow, of exercise: SessionExercise) -> SetValues? {
        let last = library.history.lastSets(for: exercise.exerciseID)
        return row.sourceIndex.flatMap { last.indices.contains($0) ? last[$0].shown(in: units) : nil }
    }

    var enteredSetCount: Int { exercises.reduce(0) { $0 + $1.enteredSets.count } }
    var emptyExerciseCount: Int { exercises.filter(\.enteredSets.isEmpty).count }

    var runningClock: (exercise: SessionExercise, row: SetRow)? {
        for exercise in exercises {
            if let row = exercise.rows.first(where: { $0.clockStartedAt != nil }) { return (exercise, row) }
        }
        return nil
    }

    // MARK: Moving around

    func show(_ exercise: SessionExercise) {
        guard exercise.id != session.currentExerciseID else { return }
        session.currentExerciseID = exercise.id
        if rest.phase(at: now) == .idle { rest.length = library.restLength(for: exercise.exerciseID) }
        saved()
    }

    // MARK: Sets

    /// The only way a number gets into a row. `nil` takes it out again.
    func enter(_ field: SetField, _ value: Double?, row rowID: UUID, of exercise: SessionExercise) {
        var rows = exercise.rows
        guard let i = rows.firstIndex(where: { $0.id == rowID }) else { return }
        let counted = rows[i].values.counts(as: exercise.kind)
        // Zero reps, seconds or distance is nothing done. A zero weight is a real answer.
        let meaningful = [.reps, .time, .distance].contains(field) && value == 0 ? nil : value
        rows[i].values.set(field, to: meaningful, units: units, kind: exercise.kind)
        if field == .time { rows[i].clockStartedAt = nil }
        finish(&rows, at: i, of: exercise, wasCounted: counted)
    }

    /// Enters last time's numbers for a row in one go: the Live Activity's Log button.
    @discardableResult
    func logPlaceholder(row rowID: UUID, of exercise: SessionExercise) -> Bool {
        var rows = exercise.rows
        guard let i = rows.firstIndex(where: { $0.id == rowID }), rows[i].values.isEmpty else { return false }
        let grey = placeholders(for: exercise)[i]
        guard grey.counts(as: exercise.kind) else { return false }
        rows[i].values = grey
        finish(&rows, at: i, of: exercise, wasCounted: false)
        return true
    }

    private func finish(_ rows: inout [SetRow], at i: Int, of exercise: SessionExercise, wasCounted: Bool) {
        let counts = rows[i].values.counts(as: exercise.kind)
        if counts != wasCounted { rows[i].enteredAt = counts ? now : nil }
        exercise.rows = rows
        if counts, !wasCounted {
            rest.start(length: library.restLength(for: exercise.exerciseID), for: exercise.id, at: now)
        }
        saved()
    }

    func addRow(to exercise: SessionExercise) {
        exercise.rows.append(SetRow())
        saved()
    }

    func deleteRow(_ rowID: UUID, of exercise: SessionExercise) {
        exercise.rows.removeAll { $0.id == rowID }
        saved()
    }

    // MARK: Clocks

    func startClock(row rowID: UUID, of exercise: SessionExercise) {
        guard exercise.kind.isTimed, exercise.rows.contains(where: { $0.id == rowID }) else { return }
        if let running = runningClock { stopClock(row: running.row.id, of: running.exercise) }
        var rows = exercise.rows
        guard let i = rows.firstIndex(where: { $0.id == rowID }) else { return }
        rows[i].clockStartedAt = now
        exercise.rows = rows
        rest.clear()
        rest.length = library.restLength(for: exercise.exerciseID)
        saved()
    }

    /// Stop enters the time.
    func stopClock(row rowID: UUID, of exercise: SessionExercise) {
        guard let row = exercise.rows.first(where: { $0.id == rowID }), let started = row.clockStartedAt else { return }
        let seconds = Int(now.timeIntervalSince(started))
        if seconds >= 1 {
            enter(.time, Double(seconds), row: rowID, of: exercise)
        } else if let i = exercise.rows.firstIndex(where: { $0.id == rowID }) {
            exercise.rows[i].clockStartedAt = nil
            saved()
        }
    }

    // MARK: Rest

    /// Whose length is on screen: the exercise that is being rested from, or else the one in front.
    var restExercise: SessionExercise {
        guard rest.phase(at: now) != .idle, let id = rest.exerciseID, let match = exercises.first(where: { $0.id == id }) else { return current }
        return match
    }

    func startRest() {
        rest.start(length: library.restLength(for: current.exerciseID), for: current.id, at: now)
        saved()
    }

    func restartRest() { rest.restart(at: now); saved() }
    func pauseRest() { rest.pause(at: now); saved() }
    func resumeRest() { rest.resume(at: now); saved() }

    func clearRest() {
        rest.clear()
        rest.length = library.restLength(for: current.exerciseID)
        saved()
    }

    /// Changes the rest that is running and what this exercise starts with from now on.
    func adjustRest(by delta: Int) {
        let length = RestTimer.adjusted(rest.length, by: delta)
        library.setRestLength(length, for: restExercise.exerciseID)
        rest.length = length
        saved()
    }

    // MARK: Exercises

    private func insert(_ exercise: Exercise, at position: Int) -> SessionExercise {
        let item = SessionExercise(exercise: exercise, order: 0,
                                   rows: GreyValues.startingRows(last: library.history.lastSets(for: exercise.id)))
        library.context.insert(item)
        item.session = session
        exercises.insert(item, at: position)
        return item
    }

    private func renumber() {
        for (order, exercise) in exercises.enumerated() { exercise.order = order }
    }

    func add(_ new: [Exercise]) {
        for exercise in new { _ = insert(exercise, at: exercises.count) }
        renumber()
        saved()
    }

    func move(from: Int, to: Int) {
        guard exercises.indices.contains(from), exercises.indices.contains(to), from != to else { return }
        exercises.insert(exercises.remove(at: from), at: to)
        renumber()
        saved()
    }

    /// The last exercise cannot be removed: a workout of nothing is what Discard is for.
    func remove(_ exercise: SessionExercise) {
        guard exercises.count > 1, let i = exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
        exercises.remove(at: i)
        if session.currentExerciseID == exercise.id { session.currentExerciseID = exercises[min(i, exercises.count - 1)].id }
        if rest.exerciseID == exercise.id { rest.clear() }
        library.context.delete(exercise)
        renumber()
        saved()
    }

    /// Puts another exercise in this one's place. Sets already entered are the user's, so they stay logged under
    /// the exercise they were done on, and the replacement comes straight after it.
    func swap(_ exercise: SessionExercise, for replacement: Exercise) {
        guard let i = exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
        let entered = exercise.enteredSets
        let new: SessionExercise
        if entered.isEmpty {
            new = insert(replacement, at: i)
            exercises.remove(at: i + 1)
            library.context.delete(exercise)
        } else {
            exercise.rows = entered
            exercise.wasSwappedOut = true
            new = insert(replacement, at: i + 1)
        }
        session.currentExerciseID = new.id
        renumber()
        if rest.phase(at: now) == .idle { rest.length = library.restLength(for: replacement.id) }
        saved()
    }

    // MARK: Ending

    struct Ending {
        var logged: LoggedSession
        /// The workout's exercises before this session changed them. Nil when nothing was changed.
        var listBefore: [String]?
        /// The list as the session left it.
        var listAfter: [String] = []
    }

    /// The exercise list as it stands, which the workout can be updated to.
    var currentList: [String] { exercises.filter { !$0.wasSwappedOut }.map(\.exerciseID) }

    /// Keeps the rows that count and drops every other one. Nil when nothing was entered, which leaves no trace.
    func end() -> Ending? {
        let list = currentList
        let before = session.originalExerciseIDs
        let (kept, dropped) = (exercises.filter { !$0.enteredSets.isEmpty }, exercises.filter(\.enteredSets.isEmpty))
        for exercise in kept {
            exercise.rows = exercise.enteredSets.map { row in
                var row = row
                row.clockStartedAt = nil
                return row
            }
        }
        exercises = kept
        dropped.forEach(library.context.delete)
        guard !exercises.isEmpty else {
            discard()
            return nil
        }
        session.endedAt = now
        rest.clear()
        renumber()
        saved()
        library.reload()
        guard let logged = library.history[session.id] else { return nil }
        guard list != before, let workout = library.workout(session.workoutID) else { return Ending(logged: logged) }
        library.saveWorkout(workout, name: workout.name, exerciseIDs: list)
        return Ending(logged: logged, listBefore: before, listAfter: list)
    }

    /// Throws the whole session away.
    func discard() {
        library.context.delete(session)
        library.save()
        library.reload()
    }
}
