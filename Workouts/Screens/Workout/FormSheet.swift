// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// How an exercise is done, and what to swap it for.
struct FormSheet: View {
    let exercise: SessionExercise
    let engine: SessionEngine
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            if let info = engine.info(exercise) {
                VStack(alignment: .leading, spacing: 0) {
                    ExerciseArtView(exercise: info).padding(.top, 12)
                    Text(info.name).type(22, .semibold, em: -0.01).padding(.top, 18).accessibilityAddTraits(.isHeader)
                    Text(muscles(info)).type(14).foregroundStyle(Palette.secondary).padding(.top, 4)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(info.instructions.enumerated()), id: \.offset) { index, step in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text((index + 1).formatted()).type(15, .semibold, digits: true).foregroundStyle(Palette.placeholder)
                                Text(step).type(15).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, 16)
                    let swaps = app.catalog.swaps(for: info, excluding: Set(engine.currentList.ids))
                    if !swaps.isEmpty {
                        SectionLabel(String(localized: "Swap for")).padding(.top, 22).padding(.bottom, 4)
                        ForEach(swaps) { other in
                            Button {
                                engine.swap(exercise, for: other)
                                dismiss()
                            } label: { SheetRow(title: other.name) }
                                .buttonStyle(.quiet)
                        }
                    }
                }
                .padding(.horizontal, Metric.margin)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .sheetStyle()
    }

    private func muscles(_ info: Exercise) -> String {
        let primary = MuscleGroup.list(info.primaryMuscles)
        guard !info.secondaryMuscles.isEmpty else { return primary }
        return "\(primary) · \(MuscleGroup.list(info.secondaryMuscles).lowercased())"
    }
}
