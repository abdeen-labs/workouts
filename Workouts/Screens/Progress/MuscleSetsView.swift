// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Progress > Sets per muscle: this week next to the last, for every muscle.
struct MuscleSetsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let weeks = MuscleSets.weeks(2, history: app.library.history, catalog: app.catalog, today: app.today), last = weeks[0], week = weeks[1]
        // The most trained first. Those with nothing at all come last, in the order of the body.
        let muscles = MuscleGroup.allCases.enumerated().sorted { a, b in
            (week[b.element] ?? 0, last[b.element] ?? 0, a.offset) < (week[a.element] ?? 0, last[a.element] ?? 0, b.offset)
        }.map(\.element)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                BackButton { dismiss() }
                Text("Sets per muscle").type(28, .semibold, em: -0.02).padding(.top, 4).accessibilityAddTraits(.isHeader)
                BodyMap(light: MuscleSets.light(week), height: 300).padding(.top, 22).padding(.bottom, 8).accessibilityHidden(true)
                SectionLabel(String(localized: "This week")).padding(.top, 14).padding(.bottom, 4)
                ForEach(muscles) { muscle in
                    row(muscle, now: week[muscle] ?? 0, last: last[muscle] ?? 0)
                }
                Explanation("A set counts in full for the muscles an exercise targets, and as half for those that help.").padding(.top, 16)
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    private func row(_ muscle: MuscleGroup, now: Double, last: Double) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(muscle.name).type(16, .medium)
                Text("Last week \(Self.sets(last))").type(13, digits: true).foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Self.sets(now)).type(20, .semibold, digits: true)
                .foregroundStyle(now > 0 ? Palette.primary : Palette.placeholder)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .hairline()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(muscle.name))
        .accessibilityValue(Text("\(Self.sets(now)) this week, \(Self.sets(last)) last week"))
    }

    /// "12" or "7.5".
    private static func sets(_ count: Double) -> String { count.formatted(.number.precision(.fractionLength(0...1))) }
}
