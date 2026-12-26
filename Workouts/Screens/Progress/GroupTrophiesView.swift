// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Profile > All trophies > Exercises: what was done of each kind of lift so far.
struct LiftTrophiesView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let rewards = app.library.rewards
        GroupPage(title: String(localized: "Exercises")) {
            ForEach(Lift.allCases, id: \.self) { lift in
                let standings = rewards.standings(for: .lift(lift), units: app.settings.units)
                if !standings.isEmpty {
                    SectionLabel(lift.name).padding(.top, 24).padding(.bottom, 4)
                    ForEach(standings) { StandingRow(standing: $0, title: $0.track.title) }
                }
            }
        }
    }
}

/// Profile > All trophies > Volume per muscle group: what was lifted with each part of the body so far.
struct RegionTrophiesView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let rewards = app.library.rewards
        GroupPage(title: String(localized: "Volume per muscle group")) {
            VStack(spacing: 0) {
                ForEach(Track.Subject.regions, id: \.self) { region in
                    ForEach(rewards.standings(for: region, units: app.settings.units)) { StandingRow(standing: $0, title: region.name ?? "") }
                }
            }
            .padding(.top, 14)
        }
    }
}

/// Profile > All trophies > Equipment: what was done with each kind so far.
struct EquipmentTrophiesView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let rewards = app.library.rewards
        GroupPage(title: String(localized: "Equipment")) {
            ForEach(EquipmentGroup.allCases, id: \.self) { equipment in
                let standings = rewards.standings(for: .equipment(equipment), units: app.settings.units)
                if !standings.isEmpty {
                    SectionLabel(equipment.name).padding(.top, 24).padding(.bottom, 4)
                    ForEach(standings) { StandingRow(standing: $0, title: $0.track.title) }
                }
            }
        }
    }
}

private struct GroupPage<Rows: View>: View {
    let title: String
    @ViewBuilder let rows: Rows
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton { dismiss() }
                Text(title).type(28, .semibold, em: -0.02).padding(.top, 4).accessibilityAddTraits(.isHeader)
                rows
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

extension Track.Subject {
    /// Nil for training as a whole.
    var name: String? {
        switch self {
        case .training: nil
        case .lift(let lift): lift.name
        case .region(let region): region.name
        case .equipment(let equipment): equipment.name
        }
    }
}
