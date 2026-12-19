// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Every exercise of the running workout: tap to jump, drag to reorder, swipe to remove, add at the end.
struct ExerciseListSheet: View {
    let engine: SessionEngine
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isPicking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(engine.session.name).type(22, .semibold, em: -0.01).padding(.top, 18).padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
                ReorderList(items: engine.exercises, handleLeads: true, move: { engine.move(from: $0, to: $1) },
                            delete: engine.exercises.count > 1 ? { exercise in withAnimation(.snappy) { engine.remove(exercise) } } : nil,
                            name: { name($0) }) { exercise in
                    row(exercise)
                }
                Button { isPicking = true } label: {
                    SheetRow(icon: "plus", title: String(localized: "Add exercise"), isQuiet: true)
                }
                .buttonStyle(.quiet)
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheetStyle([.fraction(0.7), .large])
        .sheet(isPresented: $isPicking) { PickerSheet { engine.add($0) } }
    }

    private func name(_ exercise: SessionExercise) -> String { engine.info(exercise)?.name ?? exercise.exerciseID }

    private func row(_ exercise: SessionExercise) -> some View {
        let count = exercise.enteredSets.count
        let isCurrent = exercise.id == engine.session.currentExerciseID
        return Button {
            engine.show(exercise)
            dismiss()
        } label: {
            HStack(spacing: 14) {
                Text(name(exercise)).type(17, .medium)
                    .foregroundStyle(count > 0 || isCurrent ? Palette.primary : Palette.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isCurrent { Circle().fill(Palette.accent).frame(width: 8, height: 8).accessibilityLabel(Text("Current")) }
                if count > 0 {
                    Text(exercise.kind == .cardio ? "\(count) segments" : "\(count) sets").type(14, digits: true).foregroundStyle(Palette.secondary)
                }
            }
            .padding(.vertical, 8)
            .frame(minHeight: 60)
        }
        .buttonStyle(.quiet)
    }
}
