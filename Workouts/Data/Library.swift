// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Observation
import SwiftData

/// The saved data and everything the rules allow to be done to it, apart from the running session.
@MainActor @Observable
final class Library {
    @ObservationIgnored let context: ModelContext
    /// The exercises that come with the app.
    @ObservationIgnored private let bundled: Catalog
    @ObservationIgnored let now: () -> Date

    /// All exercises there are, with the user's own.
    private(set) var catalog: Catalog { didSet { rewarded = nil } }
    /// The user's own, by name.
    private(set) var ownExercises: [CustomExercise] = []

    private(set) var history = History() { didSet { rewarded = nil } }
    @ObservationIgnored private var rewarded: (log: DayLog, rewards: Rewards)?
    private(set) var workouts: [Workout] = []
    private(set) var plans: [DayKey: [PlanItem]] = [:]
    /// The running session, if there is one.
    private(set) var active: Session?
    /// Plan items that have been started, so the plan gives way to the session.
    private(set) var startedPlanIDs: Set<UUID> = []
    /// Days before it are not judged: a log from elsewhere says nothing about the days between its workouts.
    var firstUse: DayKey
    /// From Apple Health, when the user lets the app read it. Each session in `history` carries the weight of its day.
    var bodyWeights = BodyWeights() {
        didSet { if bodyWeights != oldValue { history = History(history.sessions.map { $0.weighed(bodyWeights) }) } }
    }

    init(context: ModelContext, catalog: Catalog, firstUse: DayKey, now: @escaping () -> Date = { Date() }) {
        self.context = context
        bundled = catalog
        self.catalog = catalog
        self.firstUse = firstUse
        self.now = now
        reload()
    }

    var today: DayKey { DayKey(now()) }

    func save() {
        do { try context.save() } catch { assertionFailure("Saving failed: \(error)") }
    }

    func reload() {
        reloadExercises()
        let sessions = (try? context.fetch(FetchDescriptor<Session>(sortBy: [SortDescriptor(\.startedAt)]))) ?? []
        history = History(sessions.compactMap(LoggedSession.init).map { $0.weighed(bodyWeights) })
        active = sessions.last { $0.endedAt == nil }
        startedPlanIDs = Set(sessions.compactMap(\.planItemID))
        reloadWorkouts()
        reloadPlans()
    }

    private func reloadExercises() {
        let all = (try? context.fetch(FetchDescriptor<OwnExercise>())) ?? []
        let own = all.filter { !$0.isRemoved }.map(\.details).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let removed = all.filter(\.isRemoved).map(\.details)
        guard own != ownExercises || catalog.exercises.count != bundled.exercises.count + own.count || removed.contains(where: { catalog[$0.id] == nil }) else { return }
        ownExercises = own
        catalog = bundled.with(own.map(Exercise.init), removed: removed.map(Exercise.init))
    }

    private func reloadWorkouts() {
        workouts = (try? context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
    }

    private func reloadPlans() {
        let items = (try? context.fetch(FetchDescriptor<PlanItem>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        plans = Dictionary(grouping: items, by: \.day)
    }

    // MARK: Days

    var dayLog: DayLog {
        let all = plans.values.joined()
        let done = Set(history.sessions.map(\.day))
        return DayLog(restDays: Set(all.filter(\.isRest).map(\.day)),
                      plannedDays: Set(all.filter { !$0.isRest && !startedPlanIDs.contains($0.id) }.map(\.day)),
                      doneDays: done, activeDay: active?.day, firstDay: firstUse, today: today)
    }

    /// Worked out again when the log, the exercises or the days change.
    var rewards: Rewards {
        // Reading all three also makes the screen follow them.
        let history = history, catalog = catalog, log = dayLog
        if let rewarded, rewarded.log == log { return rewarded.rewards }
        let rewards = Rewards(history: history, catalog: catalog, log: log)
        rewarded = (log, rewards)
        return rewards
    }

    /// Plans for a day that have not been started.
    func openPlans(on day: DayKey) -> [PlanItem] {
        (plans[day] ?? []).filter { !startedPlanIDs.contains($0.id) }
    }

    /// What is planned and not started yet, by day.
    var openPlanNames: [DayKey: [String]] {
        plans.compactMapValues { items in
            let names = items.filter { !startedPlanIDs.contains($0.id) }.map { $0.isRest ? "rest day" : $0.name }
            return names.isEmpty ? nil : names
        }
    }

    @discardableResult
    func plan(_ workout: Workout?, on day: DayKey) -> PlanItem? {
        guard DayRules.canChangePlan(day, today: today) else { return nil }
        let existing = openPlans(on: day)
        if workout == nil {
            // A rest day means no workouts, so it cannot share a day with one.
            guard existing.isEmpty, history.sessions(on: day).isEmpty, active?.day != day else { return nil }
        } else {
            existing.filter(\.isRest).forEach(context.delete)
        }
        let item = PlanItem(day: day, workout: workout, createdAt: now())
        context.insert(item)
        save()
        reloadPlans()
        return item
    }

    @discardableResult
    func remove(_ item: PlanItem) -> Bool {
        guard DayRules.canChangePlan(item.day, today: today), !startedPlanIDs.contains(item.id) else { return false }
        context.delete(item)
        save()
        reloadPlans()
        return true
    }

    @discardableResult
    func replace(_ item: PlanItem, with workout: Workout?) -> Bool {
        guard DayRules.canChangePlan(item.day, today: today), !startedPlanIDs.contains(item.id) else { return false }
        if workout == nil {
            guard openPlans(on: item.day).count == 1, history.sessions(on: item.day).isEmpty, active?.day != item.day else { return false }
        }
        item.isRest = workout == nil
        item.workoutID = workout?.id
        item.name = workout?.name ?? ""
        item.exercises = workout?.exercises ?? []
        save()
        reloadPlans()
        return true
    }

    /// Puts it on another day, and leaves it where it is when that is not possible.
    @discardableResult
    func move(_ item: PlanItem, _ workout: Workout, to day: DayKey) -> Bool {
        guard day != item.day, DayRules.canChangePlan(item.day, today: today), !startedPlanIDs.contains(item.id), plan(workout, on: day) != nil else { return false }
        return remove(item)
    }

    func canSetPlans(_ workouts: [Workout?], on day: DayKey) -> Bool {
        guard DayRules.canChangePlan(day, today: today) else { return false }
        guard workouts.contains(where: { $0 == nil }) else { return true }
        return workouts.count == 1 && history.sessions(on: day).isEmpty && active?.day != day
    }

    /// Puts these on a day in place of what is planned there and not started yet. Nil is a rest day.
    @discardableResult
    func setPlans(_ workouts: [Workout?], on day: DayKey) -> Bool {
        guard canSetPlans(workouts, on: day) else { return false }
        openPlans(on: day).forEach(context.delete)
        // A day's plans are kept in the order they were made.
        for (i, workout) in workouts.enumerated() { context.insert(PlanItem(day: day, workout: workout, createdAt: now() + Double(i) / 1000)) }
        save()
        reloadPlans()
        return true
    }

    // MARK: Workouts

    func workout(_ id: UUID?) -> Workout? { workouts.first { $0.id == id } }

    @discardableResult
    func saveWorkout(_ workout: Workout?, name: String, exercises: ExerciseList) -> Workout {
        let saved: Workout
        if let workout {
            workout.name = name
            workout.exercises = exercises
            saved = workout
        } else {
            saved = Workout(name: name, exercises: exercises, createdAt: now())
            context.insert(saved)
        }
        // Days that have not ended follow the workout. Days that have, do not.
        for item in plans.values.joined() where item.workoutID == saved.id && item.day >= today && !startedPlanIDs.contains(item.id) {
            item.name = name
            item.exercises = exercises
        }
        save()
        reloadWorkouts()
        reloadPlans()
        return saved
    }

    func delete(_ workout: Workout) {
        for item in plans.values.joined() where item.workoutID == workout.id && item.day >= today && !startedPlanIDs.contains(item.id) {
            context.delete(item)
        }
        context.delete(workout)
        save()
        reloadWorkouts()
        reloadPlans()
    }

    /// Least recently done first; never done comes before everything.
    var workoutsByLastDone: [Workout] {
        var lastDone: [UUID: Date] = [:]
        for workout in workouts { lastDone[workout.id] = history.last(workoutID: workout.id)?.start }
        return workouts.sorted { a, b in
            let first = lastDone[a.id] ?? .distantPast, second = lastDone[b.id] ?? .distantPast
            return first == second ? a.createdAt < b.createdAt : first < second
        }
    }

    // MARK: Exercises

    /// Whether another exercise already has this name, so that two cannot be mixed up.
    func isTaken(exerciseName name: String, except id: String? = nil) -> Bool {
        let key = SearchText.key(name)
        return catalog.exercises.contains { $0.id != id && SearchText.key($0.name) == key }
    }

    /// Adds an exercise of the user's own, or changes it. What was logged keeps the way it was logged.
    @discardableResult
    func saveExercise(_ details: CustomExercise) -> Exercise {
        var details = details
        details.name = details.trimmedName
        let id = details.id
        if let saved = try? context.fetch(FetchDescriptor<OwnExercise>(predicate: #Predicate { $0.id == id })).first {
            saved.details = details
            saved.isRemoved = false
        } else {
            context.insert(OwnExercise(details, createdAt: now()))
        }
        save()
        reloadExercises()
        return Exercise(details)
    }

    /// Takes it out of the saved workouts too. One that was logged is still known by its name.
    func deleteExercise(_ id: String) {
        guard let saved = try? context.fetch(FetchDescriptor<OwnExercise>(predicate: #Predicate { $0.id == id })).first else { return }
        for workout in workouts where workout.exerciseIDs.contains(id) {
            let left = workout.exercises.filter { $0 != id }
            if left.isEmpty { delete(workout) } else { saveWorkout(workout, name: workout.name, exercises: left) }
        }
        if isLogged(id) { saved.isRemoved = true } else { context.delete(saved) }
        save()
        reloadExercises()
    }

    /// Also in a running workout.
    func isLogged(_ exerciseID: String) -> Bool {
        ((try? context.fetchCount(FetchDescriptor<SessionExercise>(predicate: #Predicate { $0.exerciseID == exerciseID }))) ?? 0) > 0
    }

    // MARK: Rest lengths

    func restLength(for exerciseID: String) -> Int {
        let match = FetchDescriptor<RestLength>(predicate: #Predicate { $0.exerciseID == exerciseID })
        return (try? context.fetch(match).first?.seconds) ?? RestTimer.standardLength
    }

    func setRestLength(_ seconds: Int, for exerciseID: String) {
        let match = FetchDescriptor<RestLength>(predicate: #Predicate { $0.exerciseID == exerciseID })
        if let existing = try? context.fetch(match).first {
            existing.seconds = seconds
        } else {
            context.insert(RestLength(exerciseID: exerciseID, seconds: seconds))
        }
        save()
    }

    // MARK: The past

    /// Takes a finished workout out of the log. The plan it was started from is open again today, as if it had not been done.
    /// On a day that is over it goes along, because nobody could remove it there.
    @discardableResult
    func delete(session id: UUID) -> Bool {
        guard let session = finished(id) else { return false }
        if session.day < today, let plan = plans[session.day]?.first(where: { $0.id == session.planItemID }) { context.delete(plan) }
        context.delete(session)
        save()
        reload()
        return true
    }

    private func finished(_ id: UUID) -> Session? {
        let match = FetchDescriptor<Session>(predicate: #Predicate { $0.id == id })
        return (try? context.fetch(match).first).flatMap { $0.endedAt == nil ? nil : $0 }
    }

    /// The one change to a set the past allows: a different value for a number that was already entered. It keeps the unit it
    /// was entered in, cannot add or empty a number, and cannot turn a set into something that does not count.
    @discardableResult
    func correct(session sessionID: UUID, exercise exerciseID: UUID, row rowID: UUID, _ numbers: [SetField: Double]) -> Bool {
        guard let session = finished(sessionID),
              let exercise = session.exercises.first(where: { $0.id == exerciseID }) else { return false }
        var rows = exercise.rows
        guard let i = rows.firstIndex(where: { $0.id == rowID }), numbers.keys.allSatisfy({ rows[i].values.number($0) != nil }) else { return false }
        let old = rows[i].values
        rows[i].values.correct(numbers)
        guard rows[i].values.counts(as: exercise.kind), rows[i].values != old else { return false }
        exercise.rows = rows
        save()
        reload()
        return true
    }
}

extension SetValues {
    /// Changes numbers and nothing about their units.
    mutating func correct(_ numbers: [SetField: Double]) {
        for (field, value) in numbers { correct(field, to: value) }
    }

    private mutating func correct(_ field: SetField, to value: Double) {
        switch field {
        case .weight: weight = value
        case .reps: reps = Int(value)
        case .time: seconds = Int(value)
        case .distance: distance = value
        case .incline: incline = value
        case .speed: speed = value
        case .level: level = value
        }
    }
}
