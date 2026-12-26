// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// Weeks start on Sunday here: December 6, 13 and 20, 2026.
@Suite struct WeekGoalTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 1
        return calendar
    }

    private func rewards(_ sessions: [LoggedSession], today: String) -> Rewards {
        Rewards(history: History(sessions), catalog: catalog, log: DayLog(doneDays: Set(sessions.map(\.day)), firstDay: day("2026-01-01"), today: day(today)), calendar: calendar)
    }

    private func bench(_ on: String, _ weight: Double = 95, sets: Int = 12) -> LoggedSession {
        session(on, [logged("bench-press", Array(repeating: weighted(weight, 5), count: sets))])
    }

    private func targets(_ rewards: Rewards) -> [Int] { rewards.goals.map(\.target) }

    @Test func aFirstWeekAsksForWhatStillFits() {
        #expect(rewards([], today: "2026-12-06").goals == [WeekGoal(kind: .days, target: 3), WeekGoal(kind: .sets, target: 30)])
        // Friday and Saturday, or Saturday alone.
        #expect(targets(rewards([], today: "2026-12-11")) == [2, 20] && targets(rewards([], today: "2026-12-12")) == [1, 10])
        // It goes by the first workout, not by today.
        #expect(targets(rewards([bench("2026-12-07")], today: "2026-12-12")) == [3, 30])
    }

    @Test func laterWeeksAskForAUsualOne() {
        // Four days, then two, then three.
        let days = ["2026-12-06", "2026-12-07", "2026-12-08", "2026-12-09", "2026-12-14", "2026-12-15", "2026-12-20", "2026-12-21", "2026-12-22"]
        let sessions = days.enumerated().map { bench($1, 95 + Double($0) * 5) }
        let rewards = rewards(sessions, today: "2026-12-29")
        #expect(targets(rewards) == [3, 35])
        #expect(rewards.goals.allSatisfy { $0.count == 0 && $0.session == nil })
    }

    @Test func itNeverAsksForMoreThanFiveDaysOrLessThanTwo() {
        let daily = (6...12).map { bench(String(format: "2026-12-%02d", $0)) }
        #expect(targets(rewards(daily, today: "2026-12-13"))[0] == 5)
        #expect(targets(rewards([bench("2026-12-06")], today: "2026-12-13"))[0] == 2)
    }

    @Test func aLongBreakStartsOver() {
        let daily = (6...12).map { bench(String(format: "2026-12-%02d", $0)) }
        #expect(targets(rewards(daily, today: "2027-01-05")) == [5, 80])
        #expect(targets(rewards(daily, today: "2027-01-10")) == [3, 30])
    }

    @Test func eachGoalGivesItsXPOnce() {
        // The third day reaches three days, and the 36th set thirty of them.
        let sessions = ["2026-12-06", "2026-12-07", "2026-12-08", "2026-12-09"].map { bench($0) }
        let rewards = rewards(sessions, today: "2026-12-09")
        #expect(rewards.goals.map(\.session) == [sessions[2].id, sessions[2].id] && rewards.goals.allSatisfy { $0.isReached && $0.fraction == 1 })
        #expect(rewards.xp(of: sessions[0].id) == 50 + 120)
        #expect(rewards.xp(of: sessions[2].id) == 50 + 120 + 2 * 50)
        // 48 sets, which is short of the first trophy for 50.
        #expect(rewards.xp(of: sessions[3].id) == 50 + 120)
    }

    @Test func twoWorkoutsOnADayAreOneDay() {
        #expect(rewards([bench("2026-12-06"), bench("2026-12-06")], today: "2026-12-06").goals.map(\.count) == [1, 24])
    }

    @Test func muscleGroupsCountOnceAWeek() {
        // Chest, back and legs. A second exercise for the chest adds nothing, and neither does a walk.
        func week(_ on: String, _ ids: [String]) -> LoggedSession { session(on, ids.map { logged($0, [weighted(95, 5)]) }) }
        let first = week("2026-12-06", ["bench-press", "incline-db-press", "barbell-row", "front-squat"])
        let sessions = [first, week("2026-12-13", ["bench-press", "barbell-row"]), week("2026-12-15", ["bench-press", "front-squat"])]
        let rewards = rewards(sessions, today: "2026-12-15"), goal = rewards.goals.first { $0.kind == .muscles }
        #expect(goal == WeekGoal(kind: .muscles, target: 3, count: 3, session: sessions[2].id))
    }

    @Test func whoeverOnlyRunsHasNoGoalForMuscles() {
        let run = session("2026-12-06", [logged("treadmill-running", [SetValues(seconds: 1900, distance: 5, distanceUnit: .km)])])
        #expect(rewards([run], today: "2026-12-13").goals.map(\.kind) == [.days, .sets])
    }

    @Test func someoneNewSeesTheFirstTrophies() {
        let next = rewards([], today: "2026-12-06").closest(3, among: [], units: lb)
        #expect(next.count == 1 && next[0].track.subject == .training && next[0].now.value == 0)
        #expect(rewards([], today: "2026-12-06").collection.isEmpty)
    }

    @MainActor @Test func rewardsFollowTheLog() {
        let world = World(at("2026-12-24", 12)), workout = world.workout(["bench-press"])
        let before = world.library.rewards.xp
        world.log(workout, on: "2026-12-24", [[weighted(100, 5)]])
        #expect(before == 0 && world.library.rewards.xp > 0 && world.library.rewards.goals.first?.count == 1)
    }
}
