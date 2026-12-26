// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// How an exercise is done.
struct FormSheet: View {
    let exercise: Exercise

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ExerciseArtView(exercise: exercise).padding(.top, 12)
                Text(exercise.name).type(22, .semibold, em: -0.01).padding(.top, 18).accessibilityAddTraits(.isHeader)
                Text(muscles).type(14).foregroundStyle(Palette.secondary).padding(.top, 4)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(exercise.instructions.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text((index + 1).formatted()).type(15, .semibold, digits: true).foregroundStyle(Palette.placeholder)
                            Text(step).type(15).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .sheetStyle()
    }

    private var muscles: String {
        let primary = MuscleGroup.list(exercise.primaryMuscles)
        guard !exercise.secondaryMuscles.isEmpty else { return primary }
        return "\(primary) · \(MuscleGroup.list(exercise.secondaryMuscles).lowercased())"
    }
}

extension Exercise {
    /// Whether there is anything to read about it. One the user made has no steps and no pictures.
    var hasForm: Bool { !instructions.isEmpty }
}

/// What to do instead of an exercise: the ones that are most like it, or any other.
struct SwapSheet: View {
    let exercise: SessionExercise
    let engine: SessionEngine
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isPicking = false

    var body: some View {
        ScrollView {
            if let info = engine.info(exercise) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("Swap \(info.name)").type(22, .semibold, em: -0.01).padding(.top, 18).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                    ForEach(app.catalog.swaps(for: info, excluding: Set(engine.currentList.ids))) { other in
                        Button { swap(for: other) } label: { SheetRow(title: other.name, detail: other.summaryWithEquipment) }.buttonStyle(.quiet)
                    }
                    Button { isPicking = true } label: { SheetRow(icon: "magnifyingglass", title: String(localized: "All exercises"), isQuiet: true) }
                        .buttonStyle(.quiet)
                }
                .padding(.horizontal, Metric.margin)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .sheetStyle([.fraction(0.7), .large])
        .sheet(isPresented: $isPicking) { PickerSheet(picksOne: true) { picked, _ in if let first = picked.first { swap(for: first) } } }
    }

    private func swap(for other: Exercise) {
        dismiss()
        withAnimation(.snappy) { engine.swap(exercise, for: other) }
    }
}
