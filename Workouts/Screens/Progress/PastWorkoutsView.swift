// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Every workout that was finished, newest first. A tap opens it.
struct PastWorkoutsView: View {
    private struct Month: Identifiable {
        let id: String
        var sessions: [LoggedSession]
    }

    private struct Shown: Identifiable { let id: UUID }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var shown: Shown?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                BackButton { dismiss() }
                Text("Past workouts").type(28, .semibold, em: -0.02).padding(.top, 4).accessibilityAddTraits(.isHeader)
                ForEach(months) { month in
                    SectionLabel(month.id).padding(.top, 26).padding(.bottom, 4)
                    ForEach(month.sessions) { session in
                        Button { shown = Shown(id: session.id) } label: { row(session) }.buttonStyle(.quiet)
                    }
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .toolbarVisibility(.hidden, for: .navigationBar)
        .sheet(item: $shown) { SessionSheet(id: $0.id) }
    }

    private var months: [Month] {
        app.library.history.sessions.reversed().reduce(into: []) { months, session in
            let date = session.day.date()
            let isThisYear = session.day.year == app.today.year
            let name = date.formatted(isThisYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
            if months.last?.id == name { months[months.count - 1].sessions.append(session) } else { months.append(Month(id: name, sessions: [session])) }
        }
    }

    private func row(_ session: LoggedSession) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.name).type(16, .medium)
                Text(session.day.date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).type(13, digits: true).foregroundStyle(Palette.secondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            RowValue(value: Format.minutes(session.duration))
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .hairline()
        .accessibilityElement(children: .combine)
    }
}
