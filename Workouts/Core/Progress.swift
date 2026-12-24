// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What the top of Progress says about a week.
struct WeekTotals: Sendable, Equatable {
    var workouts = 0
    var seconds: TimeInterval = 0
    var kg: Double = 0

    init(_ sessions: some Sequence<LoggedSession>) {
        for session in sessions {
            workouts += 1
            seconds += session.duration
            kg += Volume.kg(session)
        }
    }

    init(history: History, week: [DayKey]) {
        let days = Set(week)
        self.init(history.sessions.filter { days.contains($0.day) })
    }
}

extension DayKey {
    /// The days of this day's month in rows of seven from the locale's first weekday. Nil where a row starts or ends
    /// in another month.
    func month(calendar: Calendar = .current) -> [DayKey?] {
        let first = DayKey(year: year, month: month, day: 1)
        let count = calendar.range(of: .day, in: .month, for: first.date(calendar: calendar))?.count ?? 30
        let lead = first.week(calendar: calendar).firstIndex(of: first) ?? 0
        let days: [DayKey?] = Array(repeating: nil, count: lead) + (1...count).map { DayKey(year: year, month: month, day: $0) }
        return days + Array(repeating: nil, count: (7 - days.count % 7) % 7)
    }
}

extension Headline {
    /// For drawing only, in the units now in use. Nothing here is written back.
    func number(in units: UnitPreference) -> Double {
        switch measure {
        case .bestSet, .load: units.weight.fromKg(score)
        case .reps: Double(values.reps ?? 0)
        case .time: score
        case .distance: score / (values.distanceUnit?.isShort == true ? units.distance.short : units.distance).meters
        }
    }
}
