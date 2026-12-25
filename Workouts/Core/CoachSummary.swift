// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What the Coach sends to the provider: the last four weeks worked out on the phone, as short lines of text.
/// No name, no photo, and nothing older than the window apart from each exercise's best. The body weight and
/// the nutrition are in it only when the user has turned that on.
enum CoachSummary {
    static let days = 28

    /// - Parameter planned: How many of the days with a plan are listed.
    static func text(history: History, catalog: Catalog, log: DayLog, plans: [DayKey: [String]], units: UnitPreference,
                     bodyMass: BodyMass? = nil, nutrition: Nutrition = Nutrition(), planned: Int = 7) -> String {
        let today = log.today
        let first = today.adding(1 - days)
        let recent = history.sessions.filter { $0.day >= first && $0.day <= today }
        var lines = [
            "Today: \(today) (\(weekday(today))). Units: \(units.weight.rawValue), \(units.distance.rawValue).",
            "Current streak: \(log.currentStreak()) days. Workouts ever: \(history.sessions.count).",
        ]
        if let bodyMass { lines.append("Body weight: \(bodyMass.text(units.weight)), weighed on \(bodyMass.day).") }
        lines += ["", "WEEKS (seven days each, newest first)"]
        for week in 0..<(days / 7) {
            let end = today.adding(-7 * week), start = end.adding(-6)
            let span = (0..<7).map { start.adding($0) }
            let totals = WeekTotals(recent.filter { $0.day >= start && $0.day <= end })
            let marks = span.map(log.status)
            lines.append("\(start) to \(end): \(totals.workouts) workouts, \(Int(totals.seconds / 60)) min, "
                + "\(Int(units.weight.fromKg(totals.kg).rounded())) \(units.weight.rawValue) lifted, "
                + "\(marks.count { $0 == .rest }) rest days, \(marks.count { $0 == .missed }) missed days")
        }

        let regions = BodyRegion.allCases.compactMap { region -> String? in
            let weeks = (0..<(days / 7)).map { week -> Int in
                let kg = recent.filter { (week * 7..<week * 7 + 7).contains($0.day.days(until: today)) }
                    .flatMap { session in session.exercises.map { (exercise: $0, bodyKg: session.bodyKg) } }
                    .filter { catalog[$0.exercise.exerciseID].map { BodyRegion(bodyPart: $0.bodyPart) } == region }
                    .reduce(0) { $0 + Volume.kg($1.exercise, bodyKg: $1.bodyKg) }
                return Int(units.weight.fromKg(kg).rounded())
            }
            return weeks.contains { $0 > 0 } ? "\(region.name): \(weeks.map(String.init).joined(separator: ", "))" : nil
        }
        if !regions.isEmpty { lines += ["", "VOLUME BY BODY PART (\(units.weight.rawValue), newest week first)"] + regions }

        let muscles = (0..<(days / 7)).map { week in
            MuscleSets.count(recent.filter { (week * 7..<week * 7 + 7).contains($0.day.days(until: today)) }, catalog: catalog)
        }
        let trained = MuscleGroup.allCases.filter { muscle in muscles.contains { $0[muscle] != nil } }
        if !trained.isEmpty {
            lines += ["", "SETS PER MUSCLE (newest week first; one where it helps counts half, warm-ups do not count)"]
            lines += trained.map { muscle in "\(muscle.name): \(muscles.map { Format.plain($0[muscle] ?? 0) }.joined(separator: ", "))" }
        }

        if let average = nutrition.average {
            lines += ["", "NUTRITION (as logged in Apple Health, newest first, today is not over)", "average a day: \(eaten(average))"]
            lines += nutrition.days.map { "\($0.day) \(weekday($0.day)): \(eaten($0))" }
        }

        lines += ["", "WORKOUTS (newest first)"]
        lines += recent.reversed().map { session in
            "\(session.day) \(weekday(session.day)): \(session.name), \(Int((session.duration / 60).rounded())) min, \(session.setCount) sets"
        }

        lines += ["", "EXERCISES (each session's sets as reps × weight, newest first)"]
        for id in history.recentExerciseIDs {
            let entries = history.entries(for: id).filter { $0.session.day >= first && $0.session.day <= today }
            guard let exercise = entries.last?.exercise, let info = catalog[id] else { continue }
            var notes = [String]()
            if exercise.implements > 1, exercise.kind == .weighted { notes.append("weight is for each of \(exercise.implements)") }
            if exercise.isPerSide { notes.append("per side") }
            if let best = history.best(for: id) { notes.append("all-time best \(Format.headline(best))") }
            lines.append("\(info.name) [\((info.primaryMuscles).joined(separator: ", "))]" + (notes.isEmpty ? "" : " (\(notes.joined(separator: "; ")))"))
            lines += entries.reversed().map { entry in
                "  \(entry.session.day): " + sets(entry.exercise, units)
            }
        }

        let coming = plans.filter { $0.key >= today }.sorted { $0.key < $1.key }
        if !coming.isEmpty {
            lines += ["", "PLANNED"] + coming.prefix(planned).map { "\($0.key) \(weekday($0.key)): \($0.value.joined(separator: ", "))" }
        }
        return lines.joined(separator: "\n")
    }

    /// "2430 cal, 161 g protein, 263 g carbs, 77 g fat", as far as it was logged.
    private static func eaten(_ day: NutritionDay) -> String {
        [(day.kcal, "cal"), (day.protein, "g protein"), (day.carbs, "g carbs"), (day.fat, "g fat")]
            .compactMap { value, unit in value.map { "\(Int($0.rounded())) \(unit)" } }.joined(separator: ", ")
    }

    static func weekday(_ day: DayKey) -> String {
        day.date().formatted(Date.FormatStyle(locale: Locale(identifier: "en_US_POSIX")).weekday(.abbreviated))
    }
}

/// The review as it is kept on the phone.
struct SavedReview: Codable, Sendable, Equatable {
    struct Suggestion: Codable, Sendable, Equatable, Hashable { var title: String; var detail: String }
    var writtenAt: Date
    /// The first day of the week it was written in.
    var week: DayKey
    var review: String
    var suggestions: [Suggestion]

    /// All of it, as the Coach said it.
    var text: String { ([review] + suggestions.map { "\($0.title): \($0.detail)" }).joined(separator: "\n\n") }
}

enum ReviewSchedule {
    /// Opening the Coach tab asks for a new review at most once in seven days, whether or not the last try worked.
    static func isDue(lastTry: Date?, now: Date) -> Bool {
        guard let lastTry else { return true }
        return now.timeIntervalSince(lastTry) >= 7 * 24 * 3600
    }
}
