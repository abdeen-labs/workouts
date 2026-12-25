// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// How a day is marked in the week strip and the month.
enum DayStatus: Sendable, Equatable {
    case done, rest, planned, missed
    /// Today or a later day with nothing planned, or a day before the app was first used.
    case none
    /// A past day whose workout is still running.
    case inProgress
}

/// Days in a row that share one mark.
struct DayRun: Equatable, Sendable, Identifiable {
    let status: DayStatus
    let first: DayKey
    var count = 1

    var id: DayKey { first }
}

/// What is known about each day, and the rules that follow from it.
struct DayLog: Codable, Equatable, Sendable {
    var restDays: Set<DayKey> = []
    var plannedDays: Set<DayKey> = []
    /// Days on which a workout that was ended, with at least one set entered, was started.
    var doneDays: Set<DayKey> = []
    /// The day the running workout was started on.
    var activeDay: DayKey?
    /// Nothing before this day is judged.
    var firstDay: DayKey
    var today: DayKey

    func status(_ day: DayKey) -> DayStatus {
        if doneDays.contains(day) { return .done }
        if restDays.contains(day) { return .rest }
        if day < today {
            if activeDay == day { return .inProgress }
            return day < firstDay ? .none : .missed
        }
        return plannedDays.contains(day) || activeDay == day ? .planned : .none
    }

    /// The marks for days that follow each other. Done, rest and missed days join the same kind before them. What is only planned stays apart.
    func runs(_ days: [DayKey]) -> [DayRun] {
        days.reduce(into: []) { runs, day in
            let status = status(day), joins = status == .done || status == .rest || status == .missed
            if joins, let last = runs.last, last.status == status {
                runs[runs.count - 1].count += 1
            } else {
                runs.append(DayRun(status: status, first: day))
            }
        }
    }

    /// A planned rest day, or a workout ended with at least one set.
    func counts(_ day: DayKey) -> Bool {
        let status = status(day)
        return status == .done || status == .rest
    }

    func currentStreak(calendar: Calendar = .current) -> Int {
        var day = today
        // Today cannot break the streak until it is over, and neither can a day whose workout is still running.
        if !counts(day) { day = day.adding(-1, calendar: calendar) }
        if day < today, status(day) == .inProgress { day = day.adding(-1, calendar: calendar) }
        var count = 0
        while counts(day) {
            count += 1
            day = day.adding(-1, calendar: calendar)
        }
        return count
    }

    func bestStreak(calendar: Calendar = .current) -> Int {
        let days = doneDays.union(restDays).filter { $0 <= today }.sorted()
        var best = 0, run = 0
        var previous: DayKey?
        for day in days {
            run = previous?.adding(1, calendar: calendar) == day ? run + 1 : 1
            best = max(best, run)
            previous = day
        }
        return max(best, currentStreak(calendar: calendar))
    }
}

/// Rule 5: a day that has ended cannot change.
enum DayRules {
    static func canChangePlan(_ day: DayKey, today: DayKey) -> Bool { day >= today }
    static func canStart(_ day: DayKey, today: DayKey) -> Bool { day == today }
}
