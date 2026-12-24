// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

@MainActor @Suite struct NutritionTests {
    let today = day("2026-12-19")

    @Test func onlyTheLastWeekCounts() {
        let old = NutritionDay(day: day("2026-12-12"), kcal: 3000), edge = NutritionDay(day: day("2026-12-13"), kcal: 2000)
        #expect(Nutrition([old], today: today).isEmpty && Nutrition([old], today: today).average == nil)
        #expect(Nutrition([old, edge], today: today).days == [edge])
        // A day from the future or with nothing in it is no day.
        #expect(Nutrition([NutritionDay(day: day("2026-12-20"), kcal: 1), NutritionDay(day: today)], today: today).isEmpty)
    }

    @Test func theAverageLeavesOutTodayAndWhatWasNotLogged() throws {
        let now = NutritionDay(day: today, kcal: 500, protein: 30)
        let first = NutritionDay(day: day("2026-12-18"), kcal: 2000, protein: 150), second = NutritionDay(day: day("2026-12-16"), kcal: 3000)
        let week = Nutrition([second, now, first], today: today), average = try #require(week.average)
        #expect(week.days == [now, first, second] && week.leavesOutToday)
        #expect(average.kcal == 2500 && average.protein == 150 && average.carbs == nil)
        // With nothing else, today is what there is.
        #expect(Nutrition([now], today: today).average?.kcal == 500 && !Nutrition([now], today: today).leavesOutToday)
        #expect(!Nutrition([first, second], today: today).leavesOutToday)
        #expect(Format.macros(now) == "30\u{A0}g\u{A0}protein" && Format.macros(second).isEmpty)
    }

    @Test func itIsReadOnlyWhileItIsOn() async {
        let world = World(at("2026-12-19", 18)), today = today
        var meals = [NutritionDay(day: day("2026-12-18"), kcal: 2000)], asked = [DayKey]()
        let app = world.app(meals: { asked = [$0, $1]; return meals })
        await app.syncHealth()
        #expect(app.nutrition.isEmpty && asked.isEmpty)
        app.settings.showsNutrition = true
        await app.syncHealth()
        #expect(asked == [day("2026-12-13"), today] && app.nutrition.average?.kcal == 2000)
        // Nobody logs meals any more: it goes on its own.
        meals = []
        await app.syncHealth()
        #expect(app.nutrition.isEmpty)
        meals = [NutritionDay(day: today, protein: 40)]
        await app.syncHealth()
        #expect(!app.nutrition.isEmpty)
        #expect(await app.setShowsNutrition(false) == nil)
        #expect(app.nutrition.isEmpty && app.settings.showsNutrition == false)
    }
}
