// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What a trophy is for.
enum Goal: Hashable, Sendable, CaseIterable {
    /// The most in one set. For a bodyweight exercise, the weight is what was added.
    case weight, reps, time, distance
    /// Everything together.
    case volume, totalReps, sets
    /// Of training as a whole, not of one exercise.
    case workouts, streak

    static func of(_ kind: ExerciseKind) -> [Goal] {
        switch kind {
        case .weighted: [.weight, .totalReps, .sets]
        case .bodyweight: [.reps, .weight, .totalReps, .sets]
        case .repsOnly: [.reps, .totalReps, .sets]
        case .hold: [.time, .sets]
        case .cardio: [.time, .distance]
        case .carry: [.weight, .distance, .sets]
        }
    }
}

/// The numbers trophies are given for, lowest first. A weight or a distance is compared in the unit it was entered in, so 225 lb and
/// 100 kg are the same trophy, and picking other units in Profile changes nothing.
struct Steps: Sendable, Equatable {
    /// lb, mi or ft.
    var imperial: [Double]
    /// kg, km or m, and everything that has no unit. As many as the others.
    var metric: [Double]

    init(_ imperial: [Double], _ metric: [Double]) { (self.imperial, self.metric) = (imperial, metric) }
    init(_ numbers: [Double]) { self.init(numbers, numbers) }

    func numbers(isMetric: Bool) -> [Double] { isMetric ? metric : imperial }

    /// How many of them this reaches.
    func reached(_ value: Double, isMetric: Bool) -> Int { numbers(isMetric: isMetric).prefix { value >= $0 - 1e-6 }.count }

    /// Full plates on a bar.
    static let bar = Steps([95, 135, 185, 225, 275, 315, 365, 405, 455, 495, 545, 585, 635, 700, 800, 900, 1000],
                           [40, 60, 80, 100, 120, 140, 160, 180, 200, 220, 240, 260, 280, 320, 360, 400, 450])
    static let hand = Steps([10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 120, 150], [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 60, 70])
    static let stack = Steps([20, 40, 60, 80, 100, 120, 150, 200, 250, 300, 400, 500, 600, 800, 1000],
                             [10, 20, 30, 40, 50, 60, 75, 100, 125, 150, 200, 250, 300, 400, 500])
    static let added = Steps([10, 25, 45, 70, 90, 115, 135, 180, 225], [5, 10, 20, 30, 40, 50, 60, 80, 100])

    static func of(_ goal: Goal, kind: ExerciseKind?, equipment: String?) -> Steps {
        switch goal {
        case .weight:
            if kind == .bodyweight { return added }
            return switch equipment {
            case "barbell", "ez_bar", "trap_bar", "smith_machine", "leg_press", "hack_squat", "sled": bar
            case "dumbbell", "kettlebell": hand
            default: stack
            }
        case .reps: return Steps([5, 10, 15, 20, 25, 30, 40, 50, 75, 100])
        case .time: return Steps((kind == .cardio ? [10, 20, 30, 45, 60, 90, 120, 180] : [0.5, 1, 1.5, 2, 3, 4, 5, 10]).map { $0 * 60 })
        case .distance:
            return kind == .cardio ? Steps([1, 3, 6, 10, 13.1, 26.2, 50, 100], [2, 5, 10, 15, 21.1, 42.2, 80, 160])
                : Steps([50, 100, 150, 200, 300, 400, 500], [15, 30, 45, 60, 90, 120, 150])
        case .volume:
            return Steps([10_000, 25_000, 50_000, 100_000, 250_000, 500_000, 1_000_000, 2_500_000, 5_000_000, 10_000_000],
                         [5000, 10_000, 25_000, 50_000, 100_000, 250_000, 500_000, 1_000_000, 2_500_000, 5_000_000])
        case .totalReps: return Steps([100, 500, 1000, 2500, 5000, 10_000, 25_000, 50_000, 100_000])
        case .sets: return Steps([25, 100, 250, 500, 1000, 2500, 5000, 10_000])
        case .workouts: return Steps([1, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000])
        case .streak: return Steps([7, 14, 30, 60, 100, 200, 365, 500, 1000, 2000])
        }
    }
}

/// A number with the unit it is shown in, if it has one.
struct Amount: Sendable, Equatable {
    var value: Double
    var weight: WeightUnit?
    var distance: DistanceUnit?

    var isMetric: Bool { weight.map { $0 == .kg } ?? distance.map { $0 == .km || $0 == .m } ?? true }

    func with(_ value: Double) -> Amount { Amount(value: value, weight: weight, distance: distance) }
}

/// One goal of one exercise, of a group of them, or of training as a whole.
struct Track: Hashable, Sendable {
    enum Subject: Hashable, Sendable {
        case training, exercise(String), region(BodyRegion), equipment(EquipmentGroup)
    }

    var goal: Goal
    var subject = Subject.training
}

extension Track.Subject {
    /// Every group there are trophies for. The full body is not a muscle group.
    static let groups = regions + EquipmentGroup.allCases.map(Self.equipment)
    static let regions = BodyRegion.allCases.filter { $0 != .fullBody }.map(Self.region)

    /// The groups that the sets of an exercise count toward. Each set counts once for a part of the body, so a bench press is chest and
    /// not triceps too.
    static func groups(of exercise: Exercise) -> [Self] {
        guard exercise.kind != .cardio, !exercise.isStretch else { return [] }
        return [.region(BodyRegion(bodyPart: exercise.bodyPart)), EquipmentGroup(slug: exercise.equipment).map(Self.equipment)]
            .compactMap { $0 }.filter(groups.contains)
    }

    /// What a group is followed by.
    fileprivate var goals: [Goal] {
        switch self {
        case .region: [.volume]
        case .equipment(.bodyweight): [.totalReps, .sets]
        case .equipment: [.volume, .totalReps, .sets]
        case .training, .exercise: []
        }
    }
}

struct Trophy: Sendable, Identifiable, Equatable {
    struct ID: Hashable, Sendable { var track: Track; var step: Int }

    var id: ID
    var kind: ExerciseKind?
    var material: TrophyMaterial
    var amount: Amount
    var day: DayKey
    /// Nil when a rest day kept the streak going.
    var session: UUID?
    var track: Track { id.track }
}

/// How far a goal is on the way to its next trophy.
struct Standing: Sendable, Identifiable, Equatable {
    var track: Track
    var kind: ExerciseKind?
    var now: Amount
    /// Nil once every trophy is earned.
    var next: Amount?
    /// What the next one is made of, or the last one if there is no next.
    var material: TrophyMaterial
    var last: Trophy?
    /// How much of the way from the last trophy to the next one is done. Tells which is closest: 205 of 225 lb is not nearly there.
    var closeness: Double
    /// What is shown, which has to agree with the two numbers.
    var fraction: Double { next.map { min(1, max(0, now.value / $0.value)) } ?? 1 }
    var id: Track { track }
}

/// One of the trophies of a goal, earned or not.
struct Rung: Sendable, Identifiable, Equatable {
    /// Counted from 1.
    var step: Int
    var material: TrophyMaterial
    var amount: Amount
    var isEarned: Bool
    /// The day it was reached. A strong first set reaches several at once.
    var day: DayKey?
    var id: Int { step }
}

struct Level: Sendable, Equatable {
    let xp: Int
    let number: Int

    /// Each level takes 250 XP more than the one before it.
    init(xp: Int) {
        self.xp = xp
        var number = 1
        while xp >= Self.start(of: number + 1) { number += 1 }
        self.number = number
    }

    static func start(of number: Int) -> Int { 125 * number * (number - 1) }

    /// What the next one still takes.
    var left: Int { Self.start(of: number + 1) - xp }
    var fraction: Double { Double(xp - Self.start(of: number)) / Double(Self.start(of: number + 1) - Self.start(of: number)) }
}

/// Trophies and XP. Both are worked out from the log and never stored, so a corrected number or a deleted workout corrects them too, and
/// imported workouts count.
struct Rewards: Sendable {
    enum XP {
        static let set = 10, workout = 50, best = 50, trophy = 100
    }

    /// Oldest first.
    private(set) var trophies: [Trophy] = []
    private(set) var xp = 0
    private var sessions: [UUID: Int] = [:]
    private var tallies: [Track: Tally] = [:]

    private struct Tally {
        var kind: ExerciseKind?
        var steps: Steps
        var reached = 0
        /// In kg, meters, seconds, or a count.
        var value = 0.0
        var last: Trophy?
    }

    var level: Level { Level(xp: xp) }

    /// The XP of one workout.
    func xp(of session: UUID) -> Int { sessions[session] ?? 0 }

    func trophies(of session: UUID) -> [Trophy] { trophies.filter { $0.session == session } }

    /// The trophy each goal has got to, the best material first and then the newest. A better one takes the place of the one before it.
    var collection: [Trophy] {
        trophies.enumerated().filter { tallies[$0.element.track]?.last?.id == $0.element.id }
            .sorted { ($0.element.material, $0.offset) > ($1.element.material, $1.offset) }.map(\.element)
    }

    init(history: History, catalog: Catalog, log: DayLog, calendar: Calendar = .current) {
        let bests = history.bests(upTo: history.sessions.count - 1)
        // A streak is reached with the first workout of its last day.
        var streaks: [(day: DayKey, days: Int)] = []
        for day in log.doneDays.union(log.restDays).filter({ $0 <= log.today }).sorted() {
            streaks.append((day, streaks.last.map { $0.day.adding(1, calendar: calendar) == day ? $0.days + 1 : 1 } ?? 1))
        }
        var open = streaks[...]
        func streak(through day: DayKey, _ session: UUID?) {
            while let next = open.first, next.day <= day {
                raise(Track(goal: .streak), to: Double(next.days), Amount(value: Double(next.days)), kind: nil, equipment: nil,
                      day: next.day, session: next.day == day ? session : nil)
                open.removeFirst()
            }
        }

        for (i, session) in history.sessions.enumerated() {
            streak(through: session.day, session.id)
            raise(Track(goal: .workouts), to: Double(i + 1), Amount(value: Double(i + 1)), kind: nil, equipment: nil, day: session.day, session: session.id)
            var seen: Set<String> = []
            for exercise in session.exercises where !exercise.workingSets.isEmpty && seen.insert(exercise.exerciseID).inserted {
                let all = session.exercises.filter { $0.exerciseID == exercise.exerciseID }
                add(all.flatMap(\.workingSets).map(\.values), of: exercise, equipment: catalog[exercise.exerciseID]?.equipment, in: session)
            }
            addGroups(of: session, catalog)
            give(XP.workout + session.setCount * XP.set + bests[i].count * XP.best, to: session.id)
        }
        streak(through: log.today, nil)
    }

    private mutating func give(_ xp: Int, to session: UUID?) {
        self.xp += xp
        if let session { sessions[session, default: 0] += xp }
    }

    private mutating func add(_ sets: [SetValues], of exercise: LoggedExercise, equipment: String?, in session: LoggedSession) {
        for goal in Goal.of(exercise.kind) {
            let track = Track(goal: goal, subject: .exercise(exercise.exerciseID))
            func raise(_ value: Double, _ amount: Amount) {
                self.raise(track, to: value, amount, kind: exercise.kind, equipment: equipment, day: session.day, session: session.id)
            }
            switch goal {
            case .totalReps, .sets:
                let more = goal == .sets ? sets.count : sets.reduce(0) { $0 + ($1.reps ?? 0) }
                let total = (tallies[track]?.value ?? 0) + Double(more)
                raise(total, Amount(value: total))
            case .weight:
                let weights = sets.compactMap { set in set.weight.map { Amount(value: $0, weight: set.weightUnit ?? .kg) } }
                if let most = weights.max(by: { $0.weight!.toKg($0.value) < $1.weight!.toKg($1.value) }), most.value > 0 {
                    raise(most.weight!.toKg(most.value), most)
                }
            case .distance:
                let isShort = exercise.kind == .carry
                let distances = sets.compactMap { set -> Amount? in
                    guard let value = set.distance, let entered = set.distanceUnit else { return nil }
                    let long: DistanceUnit = entered == .mi || entered == .ft ? .mi : .km, unit = isShort ? long.short : long
                    return Amount(value: entered.toMeters(value) / unit.meters, distance: unit)
                }
                if let most = distances.max(by: { $0.distance!.toMeters($0.value) < $1.distance!.toMeters($1.value) }), most.value > 0 {
                    raise(most.distance!.toMeters(most.value), most)
                }
            case .reps:
                // With help it is another exercise.
                if let most = sets.filter({ ($0.weight ?? 0) >= 0 }).compactMap(\.reps).max() { raise(Double(most), Amount(value: Double(most))) }
            case .time:
                if let most = sets.compactMap(\.seconds).max() { raise(Double(most), Amount(value: Double(most))) }
            case .volume, .workouts, .streak: break
            }
        }
    }

    /// A workout adds to each group once, after all of its exercises, so that it earns at most one trophy for each goal. The body's own weight
    /// is left out of the volume: it is only known from Apple Health, and turning that off must not take a trophy away.
    private mutating func addGroups(of session: LoggedSession, _ catalog: Catalog) {
        struct Sum { var kg = 0.0, reps = 0, sets = 0, unit: WeightUnit? }
        var sums: [Track.Subject: Sum] = [:]
        for exercise in session.exercises where exercise.kind != .cardio {
            guard let info = catalog[exercise.exerciseID] else { continue }
            let sets = exercise.workingSets.map(\.values), kg = Volume.kg(exercise, bodyKg: nil)
            for subject in Track.Subject.groups(of: info) {
                var sum = sums[subject] ?? Sum()
                sum.kg += kg
                sum.reps += sets.reduce(0) { $0 + ($1.reps ?? 0) }
                sum.sets += sets.count
                sum.unit = sets.last { $0.weight != nil }?.weightUnit ?? sum.unit
                sums[subject] = sum
            }
        }
        for subject in Track.Subject.groups {
            guard let sum = sums[subject] else { continue }
            for goal in subject.goals {
                let more = goal == .volume ? sum.kg : Double(goal == .totalReps ? sum.reps : sum.sets)
                guard more > 0 else { continue }
                let track = Track(goal: goal, subject: subject), total = (tallies[track]?.value ?? 0) + more
                let amount = goal == .volume ? Amount(value: (sum.unit ?? .kg).fromKg(total), weight: sum.unit ?? .kg) : Amount(value: total)
                raise(track, to: total, amount, kind: nil, equipment: nil, day: session.day, session: session.id)
            }
        }
    }

    /// Gives the trophy when a step is reached. Several at once are one trophy, the highest: a first bench press with 225 lb is not four.
    private mutating func raise(_ track: Track, to value: Double, _ amount: Amount, kind: ExerciseKind?, equipment: String?, day: DayKey, session: UUID?) {
        var tally = tallies[track] ?? Tally(kind: kind, steps: .of(track.goal, kind: kind, equipment: equipment))
        tally.value = max(tally.value, value)
        let reached = tally.steps.reached(amount.value, isMetric: amount.isMetric)
        if reached > tally.reached {
            tally.reached = reached
            let numbers = tally.steps.numbers(isMetric: amount.isMetric)
            let trophy = Trophy(id: .init(track: track, step: reached), kind: kind, material: TrophyMaterial(step: reached, of: numbers.count),
                                amount: amount.with(numbers[reached - 1]), day: day, session: session)
            tally.last = trophy
            trophies.append(trophy)
            give(XP.trophy, to: session)
        }
        tallies[track] = tally
    }

    // MARK: What comes next

    /// The goals of an exercise, of a group, or of training as a whole, that something was logged for.
    func standings(for subject: Track.Subject, units: UnitPreference) -> [Standing] {
        Goal.allCases.compactMap { standing(Track(goal: $0, subject: subject), units: units) }
    }

    /// The trophies that are closest, one for each exercise and group.
    func closest(_ count: Int, among subjects: [Track.Subject], units: UnitPreference) -> [Standing] {
        let best = ([.training] + subjects).compactMap { subject in
            standings(for: subject, units: units).filter { $0.next != nil }.max { $0.closeness < $1.closeness }
        }
        let sorted = best.enumerated().sorted { ($1.element.closeness, $0.offset) < ($0.element.closeness, $1.offset) }.map(\.element)
        // A group with a single exercise counts the same as that exercise, which is enough to show.
        return Array(sorted.enumerated().filter { i, one in !sorted[..<i].contains { $0.track.goal == one.track.goal && $0.now == one.now } }
            .map(\.element).prefix(count))
    }

    /// Every trophy of a goal, first to last. Those that were earned keep the unit they were earned in.
    func ladder(_ track: Track, units: UnitPreference) -> [Rung] {
        guard let tally = tallies[track], let (now, reached) = progress(track, units) else { return [] }
        let numbers = tally.steps.numbers(isMetric: now.isMetric), earned = trophies.filter { $0.track == track }
        return numbers.indices.map { i in
            let step = i + 1, by = earned.first { $0.id.step >= step }
            var amount = now.with(numbers[i])
            if let by { amount = by.amount.with(tally.steps.numbers(isMetric: by.amount.isMetric)[i]) }
            return Rung(step: step, material: TrophyMaterial(step: step, of: numbers.count), amount: amount, isEarned: step <= reached, day: by?.day)
        }
    }

    func standing(_ track: Track, units: UnitPreference) -> Standing? {
        guard let tally = tallies[track], let (now, reached) = progress(track, units) else { return nil }
        let numbers = tally.steps.numbers(isMetric: now.isMetric)
        let material = TrophyMaterial(step: reached + 1, of: numbers.count)
        guard reached < numbers.count else {
            return Standing(track: track, kind: tally.kind, now: now, next: nil, material: material, last: tally.last, closeness: 1)
        }
        let next = numbers[reached], from = reached > 0 ? numbers[reached - 1] : 0
        return Standing(track: track, kind: tally.kind, now: now, next: now.with(next), material: material, last: tally.last,
                        closeness: min(1, max(0, (now.value - from) / (next - from))))
    }

    /// How far a goal is in the units that are shown, and how many steps that is.
    private func progress(_ track: Track, _ units: UnitPreference) -> (now: Amount, reached: Int)? {
        guard let tally = tallies[track] else { return nil }
        let now: Amount
        switch track.goal {
        case .weight, .volume: now = Amount(value: units.weight.fromKg(tally.value), weight: units.weight)
        case .distance:
            let unit = tally.kind == .carry ? units.distance.short : units.distance
            now = Amount(value: tally.value / unit.meters, distance: unit)
        default: now = Amount(value: tally.value)
        }
        // In other units than the sets, the number can be past a step that has no trophy yet. What comes next is above both.
        return (now, max(tally.reached, tally.steps.reached(now.value, isMetric: now.isMetric)))
    }
}
