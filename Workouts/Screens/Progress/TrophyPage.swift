// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// One goal: the trophy it has got to, how far the next one is, and all of them.
struct TrophyPage: View {
    let track: Track
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .footnote) private var column: CGFloat = 98

    var body: some View {
        let units = app.settings.units, rewards = app.library.rewards
        let rungs = rewards.ladder(track, units: units), standing = rewards.standing(track, units: units)
        let goal = track.goal.title(standing?.kind), subject = track.subject.name(app.catalog)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                BackButton { dismiss() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(subject ?? goal).type(28, .semibold, em: -0.02).accessibilityAddTraits(.isHeader)
                    if subject != nil { Text(goal).type(15).foregroundStyle(Palette.secondary) }
                }
                .padding(.top, 4)
                if let best = rungs.last(where: \.isEarned) { hero(best) }
                if let standing, let next = standing.next {
                    SectionLabel(String(localized: "Next")).padding(.top, 28).padding(.bottom, 4)
                    StandingLabel(statue: track.statue(app.catalog), material: standing.material, isEarned: false, title: standing.material.name,
                                  detail: standing.progress(to: next), fraction: standing.fraction)
                }
                if !rungs.isEmpty {
                    SectionLabel(String(localized: "\(rungs.count(where: \.isEarned)) of \(rungs.count) earned")).padding(.top, 28).padding(.bottom, 14)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: min(column, 150)), spacing: 12, alignment: .top)], spacing: 24) { ForEach(rungs) { cell($0) } }
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    private func hero(_ rung: Rung) -> some View {
        let detail = [amount(rung), rung.day.map { Format.dayAndMonth($0, today: app.today) }].compactMap { $0 }.joined(separator: " · ")
        return VStack(spacing: 0) {
            TrophyArt(statue: track.statue(app.catalog), material: rung.material, isTrimmed: true, size: 230)
            Text(rung.material.name).type(22, .semibold, em: -0.01).padding(.top, 14)
            Text(detail).type(15, digits: true).foregroundStyle(Palette.secondary).padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
        .accessibilityElement(children: .combine)
    }

    private func cell(_ rung: Rung) -> some View {
        VStack(spacing: 0) {
            TrophyArt(statue: track.statue(app.catalog), material: rung.material, isEarned: rung.isEarned, isTrimmed: true, size: 160)
            Text(Format.trophy(rung.amount, track.goal)).type(13, .medium, digits: true).padding(.top, 8)
            Text(rung.material.name).type(12).foregroundStyle(Palette.secondary).padding(.top, 2)
        }
        .foregroundStyle(rung.isEarned ? Palette.primary : Palette.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([amount(rung), rung.material.name, rung.day.map { Format.dayAndMonth($0, today: app.today) }].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityValue(rung.isEarned ? Text("Earned") : Text("Not earned"))
    }

    /// Volume is only shortened where there is no room for it.
    private func amount(_ rung: Rung) -> String {
        track.goal == .volume ? Format.amount(rung.amount, track.goal) : Format.trophy(rung.amount, track.goal)
    }
}
