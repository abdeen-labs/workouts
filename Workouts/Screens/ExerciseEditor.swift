// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Makes an exercise of the user's own, or changes one.
struct ExerciseEditor: View {
    let onSave: (Exercise) -> Void

    private enum Sheet: Identifiable { case kind, equipment, primary, secondary; var id: Self { self } }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var exercise: CustomExercise
    @State private var sheet: Sheet?
    @FocusState private var nameIsFocused: Bool

    let isNew: Bool

    /// - Parameter exercise: The one to change, or a new one with what is known about it.
    init(_ exercise: CustomExercise, isNew: Bool, onSave: @escaping (Exercise) -> Void) {
        _exercise = State(initialValue: exercise)
        self.isNew = isNew
        self.onSave = onSave
    }

    private var isTaken: Bool { app.library.isTaken(exerciseName: exercise.name, except: exercise.id) }
    private var comesInPairs: Bool { exercise.kind == .weighted && exercise.equipment.map(CustomExercise.paired.contains) == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Exercise name", text: $exercise.name, prompt: Text("Exercise name").foregroundStyle(Palette.placeholder), axis: .vertical)
                    .type(26, .semibold, em: -0.02)
                    .focused($nameIsFocused)
                    .submitLabel(.done)
                    .onChange(of: exercise.name) {
                        // A field that grows takes Return as a new line.
                        guard exercise.name.contains(where: \.isNewline) else { return }
                        exercise.name.removeAll(where: \.isNewline)
                        nameIsFocused = false
                    }
                    .padding(.top, 14).padding(.bottom, 10)
                if isTaken { Text("There's already an exercise with this name.").type(14).foregroundStyle(Palette.secondary).padding(.bottom, 10) }
                row("Logged as", exercise.kind.title, .kind)
                row("Equipment", Equipment.name(exercise.equipment), .equipment)
                row("Muscles", list(exercise.primary), .primary)
                row("Also works", list(exercise.secondary), .secondary)
                if comesInPairs {
                    toggle("Two at a time, weight for each", Binding { exercise.implements == 2 } set: { exercise.implements = $0 ? 2 : 1 })
                }
                if exercise.kind != .cardio { toggle("Each side on its own", $exercise.isPerSide) }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Text("Cancel").type(16).foregroundStyle(Palette.secondary).frame(minWidth: Metric.touch, minHeight: Metric.touch, alignment: .leading)
                }
                Spacer()
                Button(action: save) {
                    Text("Save").type(16, .semibold).frame(minWidth: Metric.touch, minHeight: Metric.touch, alignment: .trailing)
                }
                .disabled(exercise.trimmedName.isEmpty || isTaken)
                .opacity(exercise.trimmedName.isEmpty || isTaken ? 0.35 : 1)
            }
            .buttonStyle(.quiet)
            .padding(.horizontal, Metric.margin)
            .background(Palette.sheet)
        }
        .sheetStyle()
        .onAppear { if exercise.name.isEmpty { nameIsFocused = true } }
        .onChange(of: exercise.kind) {
            // A weight needs something to lift, and what is done with the body alone does not.
            switch exercise.kind {
            case .weighted, .carry: if exercise.equipment == nil { exercise.equipment = "barbell" }
            default: if exercise.equipment == "barbell" { exercise.equipment = nil }
            }
        }
        .onChange(of: exercise.equipment) {
            if exercise.equipment == nil, exercise.kind == .weighted { exercise.kind = .bodyweight }
            exercise.implements = comesInPairs && exercise.equipment == "dumbbell" && !exercise.isPerSide ? 2 : 1
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .kind:
                FilterSheet(title: String(localized: "Logged as"), options: ExerciseKind.allCases.map { ($0, $0.title) }, none: nil,
                            selection: Binding { exercise.kind } set: { exercise.kind = $0 ?? .weighted })
            case .equipment:
                FilterSheet(title: String(localized: "Equipment"), options: CustomExercise.equipment.map { ($0, Equipment.name($0)) }, none: nil,
                            selection: Binding { exercise.equipment ?? Exercise.noEquipment } set: { exercise.equipment = $0 == Exercise.noEquipment ? nil : $0 })
            case .primary: MusclesSheet(title: String(localized: "Muscles"), others: exercise.secondary, selection: $exercise.primary)
            case .secondary: MusclesSheet(title: String(localized: "Also works"), others: exercise.primary, selection: $exercise.secondary)
            }
        }
    }

    private func row(_ title: LocalizedStringResource, _ value: String, _ opens: Sheet) -> some View {
        Button {
            nameIsFocused = false
            sheet = opens
        } label: { SheetRow(title: String(localized: title)) { RowValue(value: value) } }
            .buttonStyle(.quiet)
    }

    private func toggle(_ title: LocalizedStringKey, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).type(17, .medium) }
            .toggleStyle(PlainSwitch()).padding(.vertical, 8).frame(minHeight: 64).hairline()
    }

    private func list(_ muscles: [MuscleGroup]) -> String {
        muscles.isEmpty ? String(localized: "None") : muscles.enumerated().map { $0 == 0 ? $1.name : $1.name.lowercased() }.joined(separator: ", ")
    }

    private func save() {
        onSave(app.library.saveExercise(exercise))
        dismiss()
    }
}

/// Several muscles, in the order they are picked. The first is the one it is known for.
private struct MusclesSheet: View {
    let title: String
    /// Picked for the other list, so they are not offered twice.
    let others: [MuscleGroup]
    @Binding var selection: [MuscleGroup]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(title).type(22, .semibold, em: -0.01).padding(.top, 18).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
                ForEach(MuscleGroup.allCases.filter { !others.contains($0) }) { muscle in
                    let isOn = selection.contains(muscle)
                    Button { if isOn { selection.removeAll { $0 == muscle } } else { selection.append(muscle) } } label: {
                        HStack {
                            Text(muscle.name).type(16, .medium).frame(maxWidth: .infinity, alignment: .leading)
                            SelectionMark(isOn: isOn)
                        }
                        .frame(minHeight: 54)
                        .hairline()
                    }
                    .buttonStyle(.quiet)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .haptic(.pick, on: selection)
        .sheetStyle([.fraction(0.7), .large])
    }
}

extension ExerciseKind {
    var title: String {
        switch self {
        case .weighted: String(localized: "Weight and reps")
        case .bodyweight: String(localized: "Bodyweight and reps")
        case .repsOnly: String(localized: "Reps")
        case .hold: String(localized: "Time")
        case .cardio: String(localized: "Time and distance")
        case .carry: String(localized: "Weight and distance")
        }
    }
}

/// Profile > Your exercises.
struct OwnExercisesPage: View {
    @Environment(AppModel.self) private var app
    @State private var editing: EditorTask?

    var body: some View {
        SettingsFrame(title: String(localized: "Your exercises")) {
            VStack(spacing: 0) {
                ForEach(app.library.ownExercises) { exercise in
                    OwnExerciseRow(exercise: exercise) { editing = .edit(exercise) }
                }
            }
            Button { editing = .new() } label: { SheetRow(icon: "plus", title: String(localized: "New exercise"), isQuiet: true) }.buttonStyle(.quiet)
        }
        .sheet(item: $editing) { ExerciseEditor($0.exercise, isNew: $0.isNew) { _ in } }
    }
}

private struct OwnExerciseRow: View {
    let exercise: CustomExercise
    let edit: () -> Void
    @State private var isDeleting = false
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(action: edit) { SheetRow(title: exercise.name, detail: Exercise(exercise).summaryWithEquipment) { RowValue() } }
            .buttonStyle(.quiet)
            .swipeToDelete("Delete exercise", isAsking: $isDeleting) { withAnimation(.snappy) { app.library.deleteExercise(exercise.id) } }
    }
}

/// What the editor is opened for.
struct EditorTask: Identifiable {
    let exercise: CustomExercise
    let isNew: Bool
    var id: String { exercise.id }

    static func new(_ name: String = "") -> EditorTask {
        EditorTask(exercise: CustomExercise(name: name.trimmingCharacters(in: .whitespacesAndNewlines).capitalizedFirst, equipment: "barbell"), isNew: true)
    }
    static func edit(_ exercise: CustomExercise) -> EditorTask { EditorTask(exercise: exercise, isNew: false) }
}
