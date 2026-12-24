// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
import UserNotifications
@testable import Workouts

@Suite struct ReminderRuleTests {
    let upper = Reminder.Plan(names: ["Upper"])
    let nine = ReminderSetting(isOn: true, minute: 9 * 60), eight = ReminderSetting(isOn: true, minute: 20 * 60)
    let off = ReminderSetting(minute: 0)

    func log(done: [String] = [], rest: [String] = [], active: String? = nil) -> DayLog {
        DayLog(restDays: Set(rest.map(day)), doneDays: Set(done.map(day)), activeDay: active.map(day), firstDay: day("2026-12-01"), today: day("2026-12-19"))
    }

    func workouts(_ log: DayLog, _ plans: [String: Reminder.Plan], hour: Int = 7) -> [String] {
        Reminder.upcoming(log, plans: Dictionary(uniqueKeysWithValues: plans.map { (day($0), $1) }), workout: nine, streak: off, now: at("2026-12-19", hour)).map(\.id)
    }

    func streak(_ log: DayLog, hour: Int = 7) -> Reminder? {
        Reminder.upcoming(log, plans: [:], workout: off, streak: eight, now: at("2026-12-19", hour)).first
    }

    @Test func aWorkoutIsMentionedOnItsDayUntilOneIsDone() {
        let plans = ["2026-12-19": upper, "2026-12-21": upper]
        #expect(workouts(log(), plans) == ["workout-2026-12-19", "workout-2026-12-21"])
        #expect(workouts(log(done: ["2026-12-19"]), plans) == ["workout-2026-12-21"])
        #expect(workouts(log(), plans, hour: 9) == ["workout-2026-12-21"])
        #expect(workouts(log(), ["2027-01-01": upper, "2027-01-02": upper]) == ["workout-2027-01-01"])
    }

    @Test func itSaysWhatIsPlanned() throws {
        let plans = [day("2026-12-19"): Reminder.Plan(names: ["Upper", "Walk"], duration: 77 * 60), day("2026-12-20"): Reminder.Plan(names: ["Walk"])]
        let all = Reminder.upcoming(log(), plans: plans, workout: nine, streak: off, now: at("2026-12-19", 7))
        try #require(all.count == 2)
        #expect(all[0].title == "Upper and Walk today" && all[0].text == "Takes you about 75 minutes.")
        #expect(all[1].title == "Walk today" && all[1].text == nil)
        #expect(all[0].date() == at("2026-12-19", 9))
    }

    @Test func theStreakIsMentionedOnTheDayItWouldEnd() {
        // Not done yet today.
        #expect(streak(log(done: ["2026-12-17", "2026-12-18"]))?.id == "streak-2026-12-19")
        #expect(streak(log(done: ["2026-12-17", "2026-12-18"]))?.title == "Your 2-day streak ends at midnight")
        // Done today, so tomorrow is next.
        #expect(streak(log(done: ["2026-12-18", "2026-12-19"]))?.id == "streak-2026-12-20")
        // Rest days planned ahead carry it.
        let rested = streak(log(done: ["2026-12-19"], rest: ["2026-12-20", "2026-12-21"]))
        #expect(rested?.id == "streak-2026-12-22" && rested?.title == "Your 3-day streak ends at midnight")
    }

    @Test func noStreakNothingToLose() {
        #expect(streak(log()) == nil)
        #expect(streak(log(done: ["2026-12-17"])) == nil)
        // Too late for today, and tomorrow it is over.
        #expect(streak(log(done: ["2026-12-18"]), hour: 21) == nil)
    }

    @Test func nothingIsSaidDuringAWorkoutOrWhenTurnedOff() {
        let running = log(done: ["2026-12-18"], active: "2026-12-19")
        #expect(streak(running) == nil && workouts(running, ["2026-12-19": upper, "2026-12-20": upper]).isEmpty)
        #expect(Reminder.upcoming(log(done: ["2026-12-18"]), plans: [day("2026-12-19"): upper], workout: off, streak: off, now: at("2026-12-19", 7)).isEmpty)
    }
}

/// What the app hands to iOS as the log changes.
@MainActor @Suite struct ReminderTests {
    let world = World(at("2026-12-19", 7))

    private func app(allowed: Bool = true) -> AppModel { world.app(notifications: .init { allowed } isDenied: { !allowed }) }

    @Test func remindersFollowTheLog() async throws {
        let app = app(), upper = app.library.saveWorkout(nil, name: "Upper", exercises: ["pull-up", "bicep-curl"])
        app.library.plan(upper, on: app.today)
        #expect(app.reminders.isEmpty)
        await app.setReminder(\.workoutReminder, true)
        await app.setReminder(\.streakReminder, true)
        #expect(app.reminders.map(\.id) == ["workout-2026-12-19"] && app.reminders.first?.text == nil)

        app.begin(upper)
        #expect(app.reminders.isEmpty)
        let engine = try #require(app.engine)
        engine.enter(.reps, 5, row: engine.current.rows[0].id, of: engine.current)
        app.endWorkout()
        #expect(app.reminders.map(\.id) == ["streak-2026-12-20"])

        app.library.plan(nil, on: day("2026-12-20"))
        #expect(app.reminders.map(\.id) == ["streak-2026-12-21"])
        app.settings.streakReminder.minute = 18 * 60 + 30
        #expect(app.reminders.first?.date() == at("2026-12-21", 18, 30))
        await app.setReminder(\.streakReminder, false)
        #expect(app.reminders.isEmpty && app.settings.streakReminder.minute == 18 * 60 + 30)
    }

    @Test func itKnowsHowLongAWorkoutTakes() async {
        let upper = world.workout("Upper", ["pull-up"]), walk = world.workout("Walk", ["bicep-curl"])
        world.log(upper, on: "2026-12-17", [[SetValues(reps: 8)]])
        let app = app()
        app.library.plan(upper, on: app.today)
        await app.setReminder(\.workoutReminder, true)
        #expect(app.reminders.first?.title == "Upper today" && app.reminders.first?.text == "Takes you about 60 minutes.")
        // Nobody knows about the walk yet, so it says nothing about the time.
        app.library.plan(walk, on: app.today)
        #expect(app.reminders.first?.title == "Upper and Walk today" && app.reminders.first?.text == nil)
    }

    @Test func withoutPermissionItStaysOff() async {
        let app = app(allowed: false)
        await app.setReminder(\.streakReminder, true)
        #expect(!app.settings.streakReminder.isOn && app.notificationsAreDenied)
    }

    @Test func turnedOffInTheSettingsAppNothingIsPlanned() async {
        var isDenied = false
        let app = world.app(notifications: .init { !isDenied } isDenied: { isDenied })
        app.library.plan(app.library.saveWorkout(nil, name: "Upper", exercises: ["pull-up"]), on: app.today)
        await app.setReminder(\.workoutReminder, true)
        #expect(app.reminders.count == 1)
        isDenied = true
        await app.syncNotifications()
        #expect(app.reminders.isEmpty && app.settings.workoutReminder.isOn)
        isDenied = false
        await app.syncNotifications()
        #expect(app.reminders.count == 1)
    }

    @Test func iOSGetsTheDayAndTheTime() throws {
        let reminder = Reminder(kind: .streak, day: day("2026-12-20"), minute: 20 * 60 + 15, title: "Title", text: "Text")
        let request = ReminderWriter.request(reminder), trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        #expect(request.identifier == "reminder-streak-2026-12-20" && request.content.title == "Title" && request.content.body == "Text")
        #expect(trigger.dateComponents == DateComponents(year: 2026, month: 12, day: 20, hour: 20, minute: 15) && !trigger.repeats)
    }
}
