// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What the user ate on one day, added up from Apple Health. Nil is not logged, which is not the same as nothing.
struct NutritionDay: Sendable, Equatable {
    let day: DayKey
    var kcal: Double?
    /// In grams, like the next two.
    var protein: Double?
    var carbs: Double?
    var fat: Double?

    var isEmpty: Bool { kcal == nil && protein == nil && carbs == nil && fat == nil }
}

/// What was eaten in the last week. Empty when nothing was logged in it, and then the app does not mention nutrition.
struct Nutrition: Sendable, Equatable {
    static let span = 7
    /// Newest first, only those with something logged.
    private(set) var days: [NutritionDay] = []
    /// What a day comes to. Today is still going on, so it only counts when there is nothing else.
    private(set) var average: NutritionDay?

    init() {}

    init(_ days: [NutritionDay], today: DayKey) {
        let first = today.adding(1 - Self.span)
        self.days = days.filter { !$0.isEmpty && $0.day >= first && $0.day <= today }.sorted { $0.day > $1.day }
        let past = self.days.filter { $0.day != today }, counted = past.isEmpty ? self.days : past
        guard !counted.isEmpty else { return }
        // A day without a number for the fat says nothing about the fat.
        func mean(_ value: KeyPath<NutritionDay, Double?>) -> Double? {
            let values = counted.compactMap { $0[keyPath: value] }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        average = NutritionDay(day: today, kcal: mean(\.kcal), protein: mean(\.protein), carbs: mean(\.carbs), fat: mean(\.fat))
    }

    var isEmpty: Bool { days.isEmpty }
    /// Whether today was left out of the average.
    var leavesOutToday: Bool { days.count > 1 && days.first?.day == average?.day }
}
