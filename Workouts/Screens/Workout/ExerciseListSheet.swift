// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Every exercise of the running workout: tap to jump, drag to reorder, swipe to remove, hold for supersets, add at the end.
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
                ReorderList(items: engine.groups.map(Block.init), handleLeads: true, move: { engine.move(from: $0, to: $1) },
                            delete: engine.exercises.count > 1 ? { remove($0.exercises[0]) } : nil, canDelete: { $0.exercises.count == 1 },
                            name: { $0.exercises.map(name).formatted(.list(type: .and, width: .narrow)) }) { block in
                    SupersetRows(items: block.exercises, delete: remove) { exercise in
                        row(exercise).contextMenu { menu(for: exercise) }
                    }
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
        .sheet(isPresented: $isPicking) { PickerSheet { engine.add($0, asSuperset: $1) } }
    }

    /// One exercise, or a superset, which moves as a whole.
    private struct Block: Identifiable {
        let exercises: [SessionExercise]
        var id: UUID { exercises[0].id }
    }

    private func remove(_ exercise: SessionExercise) { withAnimation(.snappy) { engine.remove(exercise) } }

    @ViewBuilder private func menu(for exercise: SessionExercise) -> some View {
        let groups = engine.groups
        if !exercise.wasSwappedOut, let i = groups.firstIndex(where: { $0.contains { $0.id == exercise.id } }) {
            // One that was swapped out is only there for its sets.
            let above = i > 0 ? groups[i - 1].last : nil, below = i + 1 < groups.count ? groups[i + 1].first : nil
            SupersetButtons(above: above?.wasSwappedOut == false ? above.map(name) : nil, below: below?.wasSwappedOut == false ? below.map(name) : nil,
                            isInSuperset: exercise.superset != nil) { change in
                withAnimation(.snappy) {
                    switch change {
                    case .joinAbove: engine.joinNext(i - 1)
                    case .joinBelow: engine.joinNext(i)
                    case .separate: engine.separate(exercise)
                    }
                }
            }
        }
        if engine.exercises.count > 1 { Button("Remove", systemImage: "trash", role: .destructive) { remove(exercise) } }
    }

    private func name(_ exercise: SessionExercise) -> String { engine.info(exercise)?.name ?? exercise.exerciseID }

    private func row(_ exercise: SessionExercise) -> some View {
        let count = exercise.workingSetCount
        let isCurrent = exercise.id == engine.session.currentExerciseID
        return Button {
            engine.show(exercise)
            dismiss()
        } label: {
            HStack(spacing: 14) {
                Text(name(exercise)).type(17, .medium)
                    .foregroundStyle(!exercise.enteredSets.isEmpty || isCurrent ? Palette.primary : Palette.secondary)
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
