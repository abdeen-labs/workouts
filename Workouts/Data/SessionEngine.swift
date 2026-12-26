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
    /// Whether a monitor is asked for the heart rate during this workout.
    var measuresHeart = false
    /// The newest heart rate.
    private(set) var pulse: HeartReading?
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
        let known = workout.exercises.groups.map { $0.compactMap { library.catalog[$0] } }.filter { !$0.isEmpty }
        guard let first = known.first?.first else { return nil }
        let session = Session(workoutID: workout.id, planItemID: plan?.id, name: workout.name,
                              exercises: workout.exercises, startedAt: library.now())
        library.context.insert(session)
        var order = 0
        for group in known {
            let superset = group.count > 1 ? UUID() : nil
            for exercise in group {
                let item = SessionExercise(exercise: exercise, order: order, superset: superset,
                                           rows: GreyValues.startingRows(last: library.history.lastSets(for: exercise.id)))
                library.context.insert(item)
                item.session = session
                order += 1
            }
        }
        session.currentExerciseID = session.ordered.first?.id
        session.rest = RestTimer(length: library.restLength(for: first.id))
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
    /// The exercises as they are arranged, with those of a superset together.
    var groups: [[SessionExercise]] { exercises.supersets(\.superset) }

    /// What to go to from here: in a superset the one whose turn it is, for as long as there are sets left in it.
    var next: SessionExercise? {
        if let partner { return partner }
        let last = turns(of: current).last?.id ?? current.id
        guard let i = exercises.firstIndex(where: { $0.id == last }), exercises.indices.contains(i + 1) else { return nil }
        return exercises[i + 1]
    }

    /// Where there is something left to do, when this exercise is done: after it if possible, or else one that was skipped.
    var unfinished: SessionExercise? {
        if let partner { return partner }
        let index = currentIndex
        return (exercises[(index + 1)...] + exercises[..<index]).first(where: \.hasSetsLeft)
    }

    /// The other exercise of this superset that is next, when it has sets left.
    var partner: SessionExercise? { others(after: current).first(where: \.hasSetsLeft) }

    /// The exercises that are done in turns with this one, itself included.
    private func turns(of exercise: SessionExercise) -> [SessionExercise] {
        guard let superset = exercise.superset else { return [exercise] }
        return exercises.filter { $0.superset == superset && !$0.wasSwappedOut }
    }

    /// The others of its superset, from the one after it and around.
    private func others(after exercise: SessionExercise) -> [SessionExercise] {
        let turns = turns(of: exercise)
        guard let i = turns.firstIndex(where: { $0.id == exercise.id }) else { return turns }
        return Array(turns[(i + 1)...] + turns[..<i])
    }

    func info(_ exercise: SessionExercise) -> Exercise? { library.catalog[exercise.exerciseID] }

    func placeholders(for exercise: SessionExercise) -> [SetValues] {
        GreyValues.placeholders(rows: exercise.rows, last: library.history.lastSets(for: exercise.exerciseID), units: units)
    }

    /// Last time's numbers for one row, untouched by anything entered since.
    func lastValues(for row: SetRow, of exercise: SessionExercise) -> SetValues? {
        let last = library.history.lastSets(for: exercise.exerciseID)
        return row.sourceIndex.flatMap { last.indices.contains($0) ? last[$0].values.shown(in: units) : nil }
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
    /// - Parameter isMidSet: The user is still in this row. The rest waits for `rest(after:of:)`, because a set can count before its last
    ///   number is in: a pull-up without its added weight, or a run without its distance.
    func enter(_ field: SetField, _ value: Double?, row rowID: UUID, of exercise: SessionExercise, isMidSet: Bool = false) {
        var rows = exercise.rows
        guard let i = rows.firstIndex(where: { $0.id == rowID }) else { return }
        let counted = rows[i].values.counts(as: exercise.kind)
        // Zero reps, seconds or distance is nothing done. A zero weight is a real answer.
        let meaningful = [.reps, .time, .distance].contains(field) && value == 0 ? nil : value
        rows[i].values.set(field, to: meaningful, units: units, kind: exercise.kind)
        if field == .time { rows[i].clockStartedAt = nil }
        finish(&rows, at: i, of: exercise, wasCounted: counted, isMidSet: isMidSet)
    }

    /// Enters a row in one go, with last time's numbers where nothing was typed: the Log buttons in the app and on the Lock Screen.
    @discardableResult
    func logPlaceholder(row rowID: UUID, of exercise: SessionExercise) -> Bool {
        var rows = exercise.rows
        guard let i = rows.firstIndex(where: { $0.id == rowID }), !rows[i].values.counts(as: exercise.kind) else { return false }
        let filled = rows[i].values.filled(from: placeholders(for: exercise)[i])
        guard filled.counts(as: exercise.kind) else { return false }
        rows[i].values = filled
        finish(&rows, at: i, of: exercise, wasCounted: false)
        moveOn(after: rowID, of: exercise)
        return true
    }

    private func finish(_ rows: inout [SetRow], at i: Int, of exercise: SessionExercise, wasCounted: Bool, isMidSet: Bool = false) {
        let counts = rows[i].values.counts(as: exercise.kind)
        if counts != wasCounted { rows[i].enteredAt = counts ? now : nil }
        exercise.rows = rows
        if counts, !wasCounted, !isMidSet { beginRest(after: rows[i].id, of: exercise) }
        saved()
    }

    /// The rest after a set that was entered with `isMidSet`, once the user is done with its row.
    func rest(after rowID: UUID, of exercise: SessionExercise) {
        guard exercise.rows.first(where: { $0.id == rowID })?.values.counts(as: exercise.kind) == true else { return }
        beginRest(after: rowID, of: exercise)
        saved()
    }

    private func beginRest(after rowID: UUID, of exercise: SessionExercise) {
        if turn(after: rowID, of: exercise).isRest {
            rest.start(length: library.restLength(for: exercise.exerciseID), for: exercise.id, at: now)
        } else {
            rest.clear()
        }
    }

    /// Whose turn it is in a superset once this set is in, and whether there is a rest before it. The next exercise follows
    /// right away. The rest comes when each of them had its turn, and then it starts over with the first that has sets left.
    func turn(after rowID: UUID, of exercise: SessionExercise) -> (next: SessionExercise?, isRest: Bool) {
        let others = others(after: exercise), rows = exercise.rows
        guard !others.isEmpty, rows.first(where: { $0.id == rowID })?.isWarmUp == false else { return (nil, true) }
        let left = rows.count { !$0.isWarmUp && $0.id != rowID && !$0.values.counts(as: exercise.kind) }
        let count = rows.count { !$0.isWarmUp } - left
        if let behind = others.first(where: { $0.workingSetCount < count && $0.hasSetsLeft }) { return (behind, false) }
        let next = turns(of: exercise).first { $0.id == exercise.id ? left > 0 : $0.hasSetsLeft }
        return (next?.id == exercise.id ? nil : next, true)
    }

    /// Goes to the exercise whose turn it is. Apart from entering, because a set can count before its last number is in.
    func moveOn(after rowID: UUID, of exercise: SessionExercise) {
        guard exercise.id == session.currentExerciseID, let next = turn(after: rowID, of: exercise).next else { return }
        show(next)
    }

    /// The row to do next: the first one without a set, but no warm-up once the sets have begun.
    func openRow(of exercise: SessionExercise) -> SetRow? {
        exercise.rows.first { !$0.values.counts(as: exercise.kind) && !($0.isWarmUp && exercise.workingSetCount > 0) }
    }

    /// Makes a row a warm-up, or a set again.
    func toggleWarmUp(row rowID: UUID, of exercise: SessionExercise) {
        guard exercise.kind != .cardio, let i = exercise.rows.firstIndex(where: { $0.id == rowID }) else { return }
        var rows = exercise.rows
        GreyValues.toggleWarmUp(&rows, at: i, last: library.history.lastSets(for: exercise.exerciseID))
        exercise.rows = rows
        saved()
    }

    /// Takes all numbers out of a row again. A set that is gone needs no rest.
    func clear(row rowID: UUID, of exercise: SessionExercise) {
        guard let i = exercise.rows.firstIndex(where: { $0.id == rowID }), !exercise.rows[i].values.isEmpty else { return }
        exercise.rows[i].values = SetValues()
        exercise.rows[i].enteredAt = nil
        if rest.exerciseID == exercise.id { clearRest() } else { saved() }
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
            // A distance is typed after it.
            if info(exercise)?.fields.last == .time { moveOn(after: rowID, of: exercise) }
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

    /// What this exercise rests from now on, also in the rest that is running.
    func setRestLength(_ seconds: Int, for exercise: SessionExercise) {
        library.setRestLength(seconds, for: exercise.exerciseID)
        if restExercise.id == exercise.id { rest.length = seconds }
        saved()
    }

    // MARK: Heart rate

    /// Saved, but not announced: nothing outside the app shows it.
    func add(_ reading: HeartReading) {
        session.heart.add(reading.bpm, at: reading.date.timeIntervalSince(session.startedAt))
        library.save()
        if reading.date > pulse?.date ?? .distantPast { pulse = reading }
    }

    // MARK: Exercises

    private func insert(_ exercise: Exercise, at position: Int, superset: UUID? = nil) -> SessionExercise {
        let item = SessionExercise(exercise: exercise, order: 0, superset: superset,
                                   rows: GreyValues.startingRows(last: library.history.lastSets(for: exercise.id)))
        library.context.insert(item)
        item.session = session
        exercises.insert(item, at: position)
        return item
    }

    private func renumber() {
        for (order, exercise) in exercises.enumerated() { exercise.order = order }
    }

    /// Puts the exercises in this order. A superset of one is an exercise.
    private func arrange(_ groups: [[SessionExercise]]) {
        for group in groups {
            let superset = group.count(where: { !$0.wasSwappedOut }) > 1 ? group.lazy.compactMap(\.superset).first ?? UUID() : nil
            for exercise in group where exercise.superset != superset { exercise.superset = superset }
        }
        exercises = groups.flatMap { $0 }
        renumber()
    }

    func add(_ new: [Exercise], asSuperset: Bool = false) {
        let superset = asSuperset && new.count > 1 ? UUID() : nil
        for exercise in new { _ = insert(exercise, at: exercises.count, superset: superset) }
        renumber()
        saved()
    }

    /// Moves an exercise, or a superset as a whole. Counted in `groups`.
    func move(from: Int, to: Int) {
        var groups = groups
        guard groups.indices.contains(from), groups.indices.contains(to), from != to else { return }
        groups.insert(groups.remove(at: from), at: to)
        arrange(groups)
        saved()
    }

    /// Makes one superset of a group and the one after it.
    func joinNext(_ group: Int) {
        var groups = groups
        groups.joinNext(group)
        arrange(groups)
        saved()
    }

    /// Takes an exercise out of its superset. It comes right after it.
    func separate(_ exercise: SessionExercise) {
        var groups = groups
        guard let i = groups.firstIndex(where: { $0.contains { $0.id == exercise.id } }),
              let member = groups[i].firstIndex(where: { $0.id == exercise.id }) else { return }
        groups.separate(i, member)
        exercise.superset = nil
        arrange(groups)
        saved()
    }

    /// The last exercise cannot be removed: a workout of nothing is what Discard is for.
    func remove(_ exercise: SessionExercise) {
        guard exercises.count > 1, let i = exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
        exercises.remove(at: i)
        if session.currentExerciseID == exercise.id { session.currentExerciseID = exercises[min(i, exercises.count - 1)].id }
        if rest.exerciseID == exercise.id { rest.clear() }
        library.context.delete(exercise)
        arrange(groups)
        saved()
    }

    /// Puts another exercise in this one's place. Sets already entered are the user's, so they stay logged under
    /// the exercise they were done on, and the replacement comes straight after it.
    func swap(_ exercise: SessionExercise, for replacement: Exercise) {
        guard let i = exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
        let entered = exercise.enteredSets
        let new: SessionExercise
        if entered.isEmpty {
            new = insert(replacement, at: i, superset: exercise.superset)
            exercises.remove(at: i + 1)
            library.context.delete(exercise)
        } else {
            exercise.rows = entered
            exercise.wasSwappedOut = true
            new = insert(replacement, at: i + 1, superset: exercise.superset)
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
        var listBefore: ExerciseList?
        /// The list as the session left it.
        var listAfter: ExerciseList = []
    }

    /// The exercise list as it stands, which the workout can be updated to.
    var currentList: ExerciseList { ExerciseList(groups: groups.map { $0.filter { !$0.wasSwappedOut }.map(\.exerciseID) }) }

    /// Keeps the rows that count and drops every other one. Nil when nothing was entered, which leaves no trace.
    func end() -> Ending? {
        let list = currentList
        let before = session.original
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
        library.saveWorkout(workout, name: workout.name, exercises: list)
        return Ending(logged: logged, listBefore: before, listAfter: list)
    }

    /// Throws the whole session away.
    func discard() {
        library.context.delete(session)
        library.save()
        library.reload()
    }
}
