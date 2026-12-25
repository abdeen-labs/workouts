// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// Carries out what a model asks for in a chat: what the user could do in the app too, by the same rules. It never enters a
/// set, and what cannot be brought back it only writes down as a question. The user's tap does it, through `confirm`.
@MainActor
struct CoachActions {
    struct Result {
        /// What the model is told.
        var reply: String
        var change: CoachChange?
        init(_ reply: String, _ kind: CoachChange.Kind? = nil) {
            self.reply = reply
            change = kind.map(CoachChange.init)
        }
    }

    let library: Library
    let units: UnitPreference
    /// The log as far as the provider may see it.
    let history: History
    /// Opens a planned workout. False when it could not.
    let start: (PlanItem) -> Bool

    private var catalog: Catalog { library.catalog }

    /// - Parameter earlier: What was done or asked in the same chat before.
    func perform(_ request: CoachRequest, earlier: [CoachChange]) -> Result {
        let result = switch request {
        case .findExercises(let words, let muscle, let equipment): Result(find(words, muscle: muscle, equipment: equipment))
        case .showExercise(let name): Result(show(name))
        case .showLog(let from, let to): Result(log(from: from, to: to))
        case .createWorkout(let name, let exercises): create(name, exercises)
        case .changeWorkout(let workout, let name, let exercises): change(workout, name: name, exercises)
        case .deleteWorkout(let name): delete(name)
        case .createExercise(let name, let logged, let muscles, let helping, let equipment, let isPerSide):
            create(name, logged: logged, muscles, helping, equipment, isPerSide: isPerSide)
        case .plan(let days): plan(days)
        case .startWorkout(let name): Result(begin(name))
        case .setRest(let exercise, let seconds): rest(exercise, seconds)
        case .deleteLogged(let day, let name): deleteLogged(day, name)
        case .correctSet(let day, let exercise, let set, let isWarmUp, let numbers): correct(day, exercise, set: set, isWarmUp: isWarmUp, numbers)
        }
        if let kind = result.change?.kind, kind.needsConfirmation, earlier.contains(where: { $0.state == .asking && $0.kind == kind }) {
            return Result("You asked them this already in this chat. It waits for their tap on the button.")
        }
        return result
    }

    // MARK: Reading

    private func find(_ words: String, muscle: String, equipment: String) -> String {
        var found = catalog.search(words)
        if !muscle.isEmpty {
            let groups = MuscleGroup.allCases.filter { Self.isMeant(muscle, [$0.rawValue, $0.name]) }
            let regions = BodyRegion.allCases.filter { Self.isMeant(muscle, [$0.rawValue, $0.name] + ($0 == .lowerBody ? ["legs"] : [])) }
            guard !groups.isEmpty || !regions.isEmpty else {
                return "There is no muscle called “\(muscle)”. Use one of: \((BodyRegion.allCases.map(\.name) + MuscleGroup.allCases.map(\.name)).joined(separator: ", "))."
            }
            found = found.filter { exercise in
                regions.contains(BodyRegion(bodyPart: exercise.bodyPart))
                    || exercise.primaryMuscles.contains { MuscleGroup(slug: $0).map(groups.contains) == true }
            }
        }
        if !equipment.isEmpty {
            let kinds = catalog.equipment.filter { Self.isMeant(equipment, [$0, Equipment.name($0)]) }
            guard !kinds.isEmpty else {
                return "There is no equipment called “\(equipment)”. Use one of: \(catalog.equipment.map { Equipment.name($0) }.joined(separator: ", "))."
            }
            found = found.filter { kinds.contains($0.equipment ?? Exercise.noEquipment) }
        }
        guard !found.isEmpty else {
            let close = catalog.closest(to: words)
            return "No exercise found." + (close.isEmpty ? "" : " Closest by name: \(close.map(\.name).joined(separator: ", ")).")
        }
        // Those they have done come first.
        let done = Set(history.recentExerciseIDs), limit = 40
        let sorted = found.filter { done.contains($0.id) } + found.filter { !done.contains($0.id) }
        var lines = sorted.prefix(limit).map { line($0) + (done.contains($0.id) ? " (they have done it)" : "") }
        if found.count > limit { lines.append("and \(found.count - limit) more. Narrow it down to see them.") }
        return lines.joined(separator: "\n")
    }

    private func line(_ exercise: Exercise) -> String {
        "\(exercise.name) [\(MuscleGroup.list(exercise.primaryMuscles, capitalized: false)); \(Equipment.name(exercise.equipment).lowercasedUnlessAcronym)]"
    }

    /// Without regard to case, gaps, punctuation and a missing plural.
    private static func isMeant(_ text: String, _ names: [String]) -> Bool {
        let key = SearchText.key(text)
        return names.map(SearchText.key).contains { $0 == key || $0 == key + "s" || $0 + "s" == key }
    }

    private func show(_ name: String) -> String {
        guard let exercise = catalog.named(name) else { return unknown([name]) }
        var lines = [line(exercise)]
        lines.append("Logged as \(exercise.fields.map(\.rawValue).joined(separator: ", "))"
            + (exercise.implements > 1 && exercise.kind == .weighted ? ", the weight is for each of \(exercise.implements)" : "")
            + (exercise.isPerSide ? ", per side" : "") + ".")
        lines.append("Rest after a set: \(library.restLength(for: exercise.id)) seconds.")
        let within = library.workouts.filter { $0.exerciseIDs.contains(exercise.id) }.map(\.name)
        if !within.isEmpty { lines.append("In these workouts: \(within.joined(separator: ", ")).") }
        let swaps = catalog.swaps(for: exercise)
        if !swaps.isEmpty { lines.append("Similar: \(swaps.map(\.name).joined(separator: ", ")).") }
        let entries = history.entries(for: exercise.id)
        guard !entries.isEmpty else { return (lines + ["They have never logged it."]).joined(separator: "\n") }
        if let best = history.best(for: exercise.id) {
            let most = best.measure == .bestSet ? " Estimated one-rep max: \(Int(units.weight.fromKg(best.score).rounded())) \(units.weight.rawValue)." : ""
            lines.append("All-time best: \(Format.headline(best)).\(most)")
        }
        lines.append("Logged \(entries.count) times since \(entries[0].session.day). The latest, sets as reps × weight, newest first:")
        lines += entries.suffix(15).reversed().map { "\($0.session.day): \(sets($0.exercise))" }
        return lines.joined(separator: "\n")
    }

    private func sets(_ exercise: LoggedExercise) -> String { CoachSummary.sets(exercise, units) }

    private func log(from: String, to: String) -> String {
        let today = library.today
        guard let first = from.isEmpty ? history.sessions.first?.day ?? today : day(from) else { return notADay(from) }
        guard let last = to.isEmpty ? today : day(to) else { return notADay(to) }
        let sessions = history.sessions.filter { $0.day >= first && $0.day <= last }
        guard !sessions.isEmpty else { return "Nothing logged from \(first) to \(last)." }
        let totals = WeekTotals(sessions), limit = 120
        var lines = ["\(first) to \(last): \(totals.workouts) workouts, \(Int(totals.seconds / 60)) min, "
            + "\(Int(units.weight.fromKg(totals.kg).rounded())) \(units.weight.rawValue) lifted. Newest first:"]
        let isShort = sessions.count <= 14
        if isShort { lines.append("Sets are reps × weight.") }
        for session in sessions.reversed().prefix(limit) {
            lines.append("\(session.day) \(CoachSummary.weekday(session.day)): \(session.name), \(Int((session.duration / 60).rounded())) min")
            if isShort { lines += session.exercises.map { "  \(catalog[$0.exerciseID]?.name ?? $0.exerciseID): \(sets($0))" } }
        }
        if sessions.count > limit { lines.append("and \(sessions.count - limit) before that") }
        if !isShort { lines.append("Ask for a shorter time to see the sets.") }
        return lines.joined(separator: "\n")
    }

    // MARK: Workouts

    /// Every saved workout with the name a model knows it by.
    static func labeled(_ library: Library) -> [(label: String, workout: Workout)] {
        Array(zip(CoachSummary.labels(library.workouts.map(\.name)), library.workouts))
    }

    private func workout(_ name: String) -> Workout? {
        let all = Self.labeled(library), name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = all.first(where: { $0.label.lowercased() == name.lowercased() }) { return match.workout }
        let key = SearchText.key(name), close = all.filter { SearchText.key($0.label) == key }
        return !key.isEmpty && close.count == 1 ? close[0].workout : nil
    }

    private func noWorkout(_ name: String) -> String {
        let labels = Self.labeled(library).map(\.label)
        return "There is no saved workout called “\(name)”. " + (labels.isEmpty ? "They have none yet." : "There are: \(labels.joined(separator: ", ")).")
    }

    private func unknown(_ names: [String]) -> String {
        names.map { name in
            let close = catalog.closest(to: name)
            return "The app has no exercise called “\(name)”." + (close.isEmpty ? "" : " Closest by name: \(close.map(\.name).joined(separator: ", ")).")
        }.joined(separator: "\n")
    }

    private func isTaken(_ name: String, except workout: Workout? = nil) -> Bool {
        library.workouts.contains { $0.id != workout?.id && $0.name.lowercased() == name.lowercased() }
    }

    /// The exercises of a list as a model writes it, and the names there are none for.
    private func read(_ entries: [String]) -> (list: ExerciseList, missing: [String]) {
        var groups: [[String]] = [], missing: [String] = []
        for entry in entries {
            if let exercise = catalog.named(entry) { groups.append([exercise.id]); continue }
            let names = entry.components(separatedBy: " + ")
            missing += names.filter { catalog.named($0) == nil }
            groups.append(names.compactMap { catalog.named($0)?.id })
        }
        return (ExerciseList(groups: groups), missing)
    }

    private func create(_ name: String, _ names: [String]) -> Result {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines), (found, missing) = read(names)
        guard missing.isEmpty else { return Result("Nothing was saved. " + unknown(missing)) }
        guard !name.isEmpty, !found.isEmpty else { return Result("Nothing was saved. A workout needs a name and at least one exercise.") }
        guard !isTaken(name) else { return Result("Nothing was saved. There already is a workout called \(name): change that one, or use another name.") }
        let saved = library.saveWorkout(nil, name: name, exercises: found)
        return Result("Saved the new workout \(name): \(CoachSummary.names(found, catalog)).", .created(saved.id, .init(name: name, exercises: found)))
    }

    private func change(_ workout: String, name: String, _ names: [String]) -> Result {
        guard let saved = self.workout(workout) else { return Result(noWorkout(workout)) }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines), (found, missing) = read(names)
        guard missing.isEmpty else { return Result("Nothing was changed. " + unknown(missing)) }
        let before = CoachChange.List(name: saved.name, exercises: saved.exercises)
        let after = CoachChange.List(name: name.isEmpty ? before.name : name, exercises: found.isEmpty ? before.exercises : found)
        guard before != after else { return Result("\(before.name) is like that already.") }
        guard before.name == after.name || !isTaken(after.name, except: saved) else {
            return Result("Nothing was changed. There already is a workout called \(after.name).")
        }
        library.saveWorkout(saved, name: after.name, exercises: after.exercises)
        return Result("Changed. \(after.name) is now: \(CoachSummary.names(after.exercises, catalog)). Days it is planned for follow.",
                      .changed(saved.id, before: before, after: after))
    }

    private func delete(_ name: String) -> Result {
        guard let saved = workout(name) else { return Result(noWorkout(name)) }
        return Result("Not deleted yet. A question with a Delete button is right above your answer, and only their tap on it deletes \(saved.name).",
                      .deleted(saved.id, CoachChange.List(name: saved.name, exercises: saved.exercises)))
    }

    // MARK: Days

    private func day(_ text: String) -> DayKey? {
        // The calendar would turn a thirteenth month into the next year.
        DayKey(text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { DayKey($0.date()) == $0 ? $0 : nil }
    }

    private func notADay(_ text: String) -> String { "“\(text)” is not a day. Write days like \(library.today)." }

    private func planned(on day: DayKey) -> [CoachChange.Planned] {
        library.openPlans(on: day).map { CoachChange.Planned(workoutID: $0.workoutID, name: $0.name) }
    }

    private func plan(_ days: [CoachRequest.Day]) -> Result {
        // Everything is checked first, so a plan is made whole or not at all.
        var plans: [(day: DayKey, workouts: [Workout?])] = []
        func refuse(_ reason: String) -> Result { Result("Nothing was planned. " + reason) }
        for entry in days {
            guard let day = day(entry.day) else { return refuse(notADay(entry.day)) }
            guard DayRules.canChangePlan(day, today: library.today) else { return refuse("\(day) is over, and days that are over cannot change.") }
            // As far as the week strip goes.
            guard library.today.days(until: day) <= 52 * 7 else { return refuse("\(day) is more than a year away.") }
            guard !plans.contains(where: { $0.day == day }) else { return refuse("\(day) is there twice. Give all its workouts at once.") }
            var workouts: [Workout?] = entry.isRest ? [nil] : []
            for name in entry.workouts {
                guard let workout = workout(name) else { return refuse(noWorkout(name)) }
                workouts.append(workout)
            }
            guard library.canSetPlans(workouts, on: day) else { return refuse("\(day) cannot be a rest day, because it has a workout.") }
            plans.append((day, workouts))
        }
        let changes = plans.compactMap { day, workouts -> CoachChange.Day? in
            let before = planned(on: day), after = workouts.map { CoachChange.Planned(workoutID: $0?.id, name: $0?.name ?? "") }
            guard before.map(\.workoutID) != after.map(\.workoutID), library.setPlans(workouts, on: day) else { return nil }
            return CoachChange.Day(day: day, before: before, after: after)
        }.sorted { $0.day < $1.day }
        guard !changes.isEmpty else { return Result(days.isEmpty ? "Nothing was planned. Give at least one day." : "It is planned like that already.") }
        return Result("Planned. " + changes.map { day in
            "\(day.day): \(CoachSummary.names(day.after))" + (day.before.isEmpty ? "" : " (was \(CoachSummary.names(day.before)))")
        }.joined(separator: "; "), .planned(changes))
    }

    private func begin(_ name: String) -> String {
        guard library.active == nil else { return "Not started. Another workout is running." }
        guard let workout = workout(name) else { return noWorkout(name) }
        guard let plan = library.openPlans(on: library.today).first(where: { $0.workoutID == workout.id }) ?? library.plan(workout, on: library.today),
              start(plan) else { return "\(workout.name) could not be started." }
        return "Started \(workout.name). It covers the app now, so they read this chat when they are done."
    }

    // MARK: Exercises

    /// The ways to log an exercise, as a model names them.
    static let kinds: [(name: String, kind: ExerciseKind)] = [
        ("weight and reps", .weighted), ("bodyweight and reps", .bodyweight), ("reps", .repsOnly), ("time", .hold),
        ("time and distance", .cardio), ("weight and distance", .carry),
    ]

    private func create(_ name: String, logged: String, _ muscles: [String], _ helping: [String], _ equipment: String, isPerSide: Bool) -> Result {
        var exercise = CustomExercise(name: name.trimmingCharacters(in: .whitespacesAndNewlines), isPerSide: isPerSide)
        func refuse(_ reason: String) -> Result { Result("Nothing was added. " + reason) }
        guard !exercise.name.isEmpty else { return refuse("It needs a name.") }
        guard !library.isTaken(exerciseName: exercise.name) else { return refuse("The app already has an exercise called \(exercise.name). Use that one.") }
        guard let kind = Self.kinds.first(where: { Self.isMeant(logged, [$0.name]) })?.kind else {
            return refuse("“\(logged)” is not a way to log it. Use one of: \(Self.kinds.map(\.name).joined(separator: ", ")).")
        }
        exercise.kind = kind
        for text in muscles + helping where Self.muscle(text) == nil {
            return refuse("There is no muscle called “\(text)”. Use some of: \(MuscleGroup.allCases.map(\.name).joined(separator: ", ")).")
        }
        exercise.primary = muscles.compactMap(Self.muscle)
        exercise.secondary = helping.compactMap(Self.muscle).filter { !exercise.primary.contains($0) }
        if !equipment.isEmpty, !Self.isMeant(equipment, ["bodyweight", "none"]) {
            guard let slug = CustomExercise.equipment.first(where: { Self.isMeant(equipment, [$0, Equipment.name($0)]) }) else {
                return refuse("There is no equipment called “\(equipment)”. Use one of: \(CustomExercise.equipment.map { Equipment.name($0) }.joined(separator: ", ")).")
            }
            exercise.equipment = slug
        }
        if kind == .weighted, exercise.equipment == "dumbbell", !isPerSide { exercise.implements = 2 }
        let saved = library.saveExercise(exercise)
        return Result("Added the exercise \(line(saved)). It can be used in workouts now.", .exercise(exercise))
    }

    private static func muscle(_ text: String) -> MuscleGroup? { MuscleGroup.allCases.first { isMeant(text, [$0.rawValue, $0.name]) } }

    private func rest(_ name: String, _ seconds: Int) -> Result {
        guard let exercise = catalog.named(name) else { return Result(unknown([name])) }
        guard RestTimer.lengths.contains(seconds) else {
            return Result("Not changed. A rest lasts from \(RestTimer.lengths.lowerBound) to \(RestTimer.lengths.upperBound) seconds.")
        }
        let before = library.restLength(for: exercise.id)
        guard before != seconds else { return Result("It is \(seconds) seconds already.") }
        library.setRestLength(seconds, for: exercise.id)
        return Result("The rest after a set of \(exercise.name) is \(seconds) seconds now.", .rest(exerciseID: exercise.id, before: before, after: seconds))
    }

    private func deleteLogged(_ dayText: String, _ name: String) -> Result {
        guard let day = day(dayText) else { return Result(notADay(dayText)) }
        let all = history.sessions(on: day), key = SearchText.key(name)
        guard !all.isEmpty else { return Result("They logged no workout on \(day).") }
        let meant = key.isEmpty ? all : all.filter { SearchText.key($0.name) == key }
        func times(_ sessions: [LoggedSession]) -> String { sessions.map { "\($0.name), \(Format.minutes($0.duration))" }.joined(separator: "; ") }
        guard let session = meant.first else { return Result("They logged no \(name) on \(day). There is: \(times(all)).") }
        guard meant.count == 1 else { return Result("They logged several on \(day): \(times(meant)). They can delete the right one in the app: Today, that day, View workout.") }
        let done = CoachChange.Done(session: session.id, name: session.name, day: day, duration: session.duration)
        return Result("Not deleted yet. A question with a Delete button is right above your answer, and only their tap on it deletes \(session.name) of \(day).", .erased(done))
    }

    private func correct(_ dayText: String, _ name: String, set: Int, isWarmUp: Bool, _ numbers: [SetField: Double]) -> Result {
        guard let day = day(dayText) else { return Result(notADay(dayText)) }
        guard let exercise = catalog.named(name) else { return Result(unknown([name])) }
        // Counted through the day, as the log lists them, and the warm-ups apart, as the app numbers them.
        let rows = history.sessions(on: day).flatMap { session in
            session.exercises.filter { $0.exerciseID == exercise.id }.flatMap { logged in
                logged.sets.filter { $0.isWarmUp == isWarmUp }.map { (session: session, logged: logged, row: $0) }
            }
        }
        let kind = isWarmUp ? "warm-up set" : "set"
        guard !rows.isEmpty else { return Result("They logged no \(kind) of \(exercise.name) on \(day).") }
        guard rows.indices.contains(set - 1) else { return Result("There are \(rows.count) \(kind)s of \(exercise.name) on \(day).") }
        let (session, logged, row) = rows[set - 1]
        guard !numbers.isEmpty else { return Result("Say which numbers are wrong and what they should be.") }
        for (field, value) in numbers.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            guard row.values.number(field) != nil else {
                let fields = exercise.fields(as: logged.kind).filter { row.values.number($0) != nil }.map(\.rawValue)
                return Result("That set has no \(field.rawValue). It has: \(fields.joined(separator: ", ")). A number that was not entered cannot be added.")
            }
            // Less than nothing is help on a bodyweight exercise, and only there.
            guard value.isFinite, abs(value) < 100_000, value >= 0 || (field == .weight && logged.kind == .bodyweight) else {
                return Result("\(value) is not a \(field.rawValue).")
            }
        }
        let wrong = CoachChange.Correction(session: session.id, exercise: logged.id, row: row.id, exerciseID: exercise.id, kind: logged.kind, day: day,
                                        set: set, before: row.values, numbers: numbers)
        guard wrong.after != row.values else { return Result("It is that already.") }
        guard wrong.after.counts(as: logged.kind) else { return Result("A set needs more than that. Sets cannot be deleted.") }
        let texts = [wrong.before, wrong.after].map { Format.set($0, kind: logged.kind, units: units) }
        return Result("Not changed yet. A question with a button is right above your answer, and only their tap on it changes \(kind) \(set) from \(texts[0]) to \(texts[1]).",
                      .corrected(wrong))
    }

    // MARK: After the user's tap

    /// Whether what was done is still as the Coach left it, so taking it back takes nothing else with it.
    static func canUndo(_ change: CoachChange, in library: Library) -> Bool {
        guard change.state == .done else { return false }
        func isStill(_ id: UUID, _ list: CoachChange.List) -> Bool {
            library.workout(id).map { $0.name == list.name && $0.exercises == list.exercises } ?? false
        }
        switch change.kind {
        case .created(let id, let list): return isStill(id, list) && library.history.last(workoutID: id) == nil && library.active?.workoutID != id
        case .changed(let id, _, let after): return isStill(id, after)
        case .planned(let days):
            return days.allSatisfy { day in
                library.openPlans(on: day.day).map(\.workoutID) == day.after.map(\.workoutID)
                    && day.before.allSatisfy { $0.workoutID == nil || library.workout($0.workoutID) != nil }
                    && library.canSetPlans(day.before.map { library.workout($0.workoutID) }, on: day.day)
            }
        case .exercise(let exercise):
            return library.ownExercises.contains(exercise) && !library.isLogged(exercise.id) && !library.workouts.contains { $0.exerciseIDs.contains(exercise.id) }
        case .rest(let id, _, let after): return library.restLength(for: id) == after
        case .deleted, .corrected, .erased: return false
        }
    }

    static func undo(_ change: CoachChange, in library: Library) -> Bool {
        guard canUndo(change, in: library) else { return false }
        switch change.kind {
        case .created(let id, _): library.workout(id).map(library.delete)
        case .changed(let id, let before, _): library.workout(id).map { _ = library.saveWorkout($0, name: before.name, exercises: before.exercises) }
        case .planned(let days): for day in days { library.setPlans(day.before.map { library.workout($0.workoutID) }, on: day.day) }
        case .exercise(let exercise): library.deleteExercise(exercise.id)
        case .rest(let id, let before, _): library.setRestLength(before, for: id)
        case .deleted, .corrected, .erased: return false
        }
        return true
    }
}
