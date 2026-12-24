// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// Whether the user wants one kind of reminder, and at what time of day. Off keeps the time.
struct ReminderSetting: Codable, Equatable, Sendable {
    var isOn = false
    /// After midnight, on the clock of wherever the user is.
    var minute: Int
}

/// Something the phone says at a set time, if it is still true by then.
struct Reminder: Equatable, Sendable {
    enum Kind: String, Sendable { case workout, streak }

    /// Plans further ahead can wait until the app was opened again.
    static let span = 14

    let kind: Kind
    let day: DayKey
    let minute: Int
    let title: String
    var text: String?

    /// One of a kind for each day.
    var id: String { "\(kind.rawValue)-\(day)" }

    func date(calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day.date(calendar: calendar)) ?? .distantPast
    }

    /// What is planned on a day and not started yet.
    struct Plan: Equatable, Sendable {
        var names: [String]
        /// How long it took last time. Nil when part of it was never done.
        var duration: TimeInterval?
    }

    /// Everything to be said from now on, as far as the log and the plans go. Nothing while a workout runs: ending it changes both.
    static func upcoming(_ log: DayLog, plans: [DayKey: Plan], workout: ReminderSetting, streak: ReminderSetting,
                         now: Date, calendar: Calendar = .current) -> [Reminder] {
        guard log.activeDay == nil else { return [] }
        var all: [Reminder] = []
        if workout.isOn {
            for day in (0..<span).map({ log.today.adding($0, calendar: calendar) }) where !log.counts(day) {
                guard let plan = plans[day], !plan.names.isEmpty else { continue }
                // To the nearest five, because nobody plans their evening to the minute.
                let minutes = plan.duration.map { max(5, Int(($0 / 300).rounded()) * 5) }
                all.append(Reminder(kind: .workout, day: day, minute: workout.minute, title: String(localized: "\(plan.names.formatted(.list(type: .and))) today"),
                                    text: minutes.map { String(localized: "Takes you about \($0) minutes.") }))
            }
        }
        if streak.isOn, let last = lastChance(log, calendar: calendar) {
            all.append(Reminder(kind: .streak, day: last.day, minute: streak.minute, title: String(localized: "Your \(last.streak)-day streak ends at midnight"),
                                text: String(localized: "Log a workout or add a rest day to keep it.")))
        }
        return all.filter { $0.date(calendar: calendar) > now }
    }

    /// The first day with neither a workout nor a rest day, and the streak that ends with it. Rest days planned ahead carry it further.
    private static func lastChance(_ log: DayLog, calendar: Calendar) -> (day: DayKey, streak: Int)? {
        var then = log
        while then.counts(then.today) { then.today = then.today.adding(1, calendar: calendar) }
        let streak = then.currentStreak(calendar: calendar)
        return streak > 0 ? (then.today, streak) : nil
    }
}
