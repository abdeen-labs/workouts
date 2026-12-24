// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Progress > Nutrition: what was eaten in the last seven days, from Apple Health.
struct NutritionView: View {
    /// For the switches that are on without anything to show.
    static let nothing: LocalizedStringKey = "Nothing from the last 7 days found in Apple Health. Log meals with an app that saves them there, or allow Workouts to read nutrition in the Health app under Profile > Apps."

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let nutrition = app.nutrition
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                BackButton { dismiss() }
                Text("Nutrition").type(28, .semibold, em: -0.02).padding(.top, 4).accessibilityAddTraits(.isHeader)
                if let average = nutrition.average {
                    SectionLabel(String(localized: "Daily average")).padding(.top, 22).padding(.bottom, 4)
                    stats(average).padding(.top, 6)
                    if nutrition.leavesOutToday { Explanation("Today isn't counted yet.").padding(.top, 14) }
                }
                SectionLabel(String(localized: "Last 7 days")).padding(.top, 26).padding(.bottom, 4)
                ForEach(nutrition.days, id: \.day) { row($0) }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .toolbarVisibility(.hidden, for: .navigationBar)
        // Turned off, or a week without a meal, while it was open.
        .onChange(of: nutrition.isEmpty) { if nutrition.isEmpty { dismiss() } }
    }

    private func stats(_ day: NutritionDay) -> some View {
        let values: [(String, String)] = [
            day.kcal.map { (Format.grouped($0), String(localized: "calories")) },
            day.protein.map { (Format.grams($0), String(localized: "protein")) },
            day.carbs.map { (Format.grams($0), String(localized: "carbs")) },
            day.fat.map { (Format.grams($0), String(localized: "fat")) },
        ].compactMap { $0 }
        // Four do not fit next to each other in large text.
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: textSize.isAccessibilitySize ? 2 : 4)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            ForEach(values, id: \.1) { Stat(value: $0.0, label: $0.1, size: 22) }
        }
    }

    private func row(_ day: NutritionDay) -> some View {
        let macros = Format.macros(day)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(day.day == app.today ? String(localized: "Today") : Format.shortDay(day.day, today: app.today)).type(16, .medium)
                if !macros.isEmpty { Text(macros).type(13, digits: true).foregroundStyle(Palette.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let kcal = day.kcal { Text("\(Format.grouped(kcal)) cal").type(16, .semibold, digits: true) }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .hairline()
        .accessibilityElement(children: .combine)
    }
}
