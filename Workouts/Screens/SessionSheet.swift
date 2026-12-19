// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// What was done in one past workout. Reading only; numbers are corrected from the exercise's own page.
struct SessionSheet: View {
    let id: UUID
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            if let session = app.library.history[id] {
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.name).type(22, .semibold, em: -0.01).padding(.top, 18).accessibilityAddTraits(.isHeader)
                    Text(verbatim: "\(Format.longDay(session.day)) · \(Format.minutes(session.duration))")
                        .type(15, digits: true).foregroundStyle(Palette.secondary).padding(.top, 4).padding(.bottom, 10)
                    ForEach(session.exercises) { exercise in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.catalog[exercise.exerciseID]?.name ?? exercise.exerciseID).type(16, .medium)
                            Text(exercise.sets.map { Format.set($0.values, kind: exercise.kind, units: app.settings.units) }.joined(separator: "   "))
                                .type(15, digits: true).foregroundStyle(Palette.secondary)
                        }
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                        .hairline()
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, Metric.margin)
                .padding(.bottom, 24)
            }
        }
        .sheetStyle([.fraction(0.7), .large])
    }
}
