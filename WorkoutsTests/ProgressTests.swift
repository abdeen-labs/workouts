// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

@Suite struct ProgressTests {
    @Test func weekTotalsCoverOnlyThatWeek() {
        let press = logged("incline-db-press", [weighted(60, 10), weighted(60, 9)])
        let history = History([
            session("2026-12-13", [press], minutes: 50),
            session("2026-12-14", [press], minutes: 40),
            session("2026-12-19", [press], minutes: 52),
            session("2026-12-19", [logged("high-plank", [SetValues(seconds: 60)])], minutes: 10, hour: 18),
        ])
        let week = day("2026-12-19").week(calendar: calendar(firstWeekday: 2))
        let totals = WeekTotals(history: history, week: week)
        #expect(totals.workouts == 3)
        #expect(Format.hours(totals.seconds) == "1:42")
        // Two dumbbells of 60 lb for 19 reps, twice this week.
        #expect(Format.volume(totals.kg, .lb) == Int(60 * 19 * 2 * 2).formatted())
        // With weeks from Sunday, the 13th belongs to it too.
        #expect(WeekTotals(history: history, week: day("2026-12-19").week(calendar: calendar(firstWeekday: 1))).workouts == 4)
    }

    @Test func monthStartsOnTheLocalesFirstWeekday() {
        // 1 December 2026 is a Tuesday.
        let monday = day("2026-12-19").month(calendar: calendar(firstWeekday: 2))
        #expect(monday.prefix(2) == [nil, day("2026-12-01")])
        #expect(monday.count == 35)
        #expect(monday.compactMap { $0 }.count == 31)
        let sunday = day("2026-12-19").month(calendar: calendar(firstWeekday: 1))
        #expect(sunday.prefix(3) == [nil, nil, day("2026-12-01")])
        #expect(day("2027-02-10").month(calendar: calendar(firstWeekday: 2)).count == 28)
    }

    @Test func aBodyweightChartCountsReps() {
        func number(_ sets: SetValues..., body: Double? = nil) -> Double? { Headline.of(logged("pull-up", sets), bodyKg: body)?.number(in: kg) }
        #expect(number(weighted(nil, 9), weighted(nil, 7)) == 9)
        // With weight added it is the one-rep max, body and all.
        #expect(number(weighted(20, 1, .kg), body: 80) == 100)
    }

    @Test func aChartMixesUnitsOnOneScale() {
        let pounds = Headline.of(logged("bench-press", [weighted(100, 10, .lb)]))!
        let kilos = Headline.of(logged("bench-press", [weighted(WeightUnit.lb.toKg(100), 10, .kg)]))!
        #expect(abs(pounds.number(in: lb) - kilos.number(in: lb)) < 1e-9)
        let miles = Headline.of(logged("incline-treadmill-walk", [SetValues(seconds: 600, distance: 1, distanceUnit: .mi)]))!
        #expect(abs(miles.number(in: kg) - 1.609344) < 1e-9)
    }
}
