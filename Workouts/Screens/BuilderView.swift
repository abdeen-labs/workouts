// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// A workout is a name and an ordered list. Nothing else is configured here.
struct BuilderView: View {
    let workout: Workout?
    let onSave: (Workout) -> Void

    private struct Entry: Identifiable { let id = UUID(); let exercise: Exercise }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var entries: [Entry] = []
    @State private var isPicking = false
    @State private var deleting: DoomedWorkout?
    @FocusState private var nameIsFocused: Bool

    init(workout: Workout?, onSave: @escaping (Workout) -> Void) {
        self.workout = workout
        self.onSave = onSave
        _name = State(initialValue: workout?.name ?? "")
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Text("Cancel").type(16).foregroundStyle(Palette.secondary).frame(minWidth: Metric.touch, minHeight: Metric.touch, alignment: .leading)
                }
                Spacer()
                Button {
                    onSave(app.library.saveWorkout(workout, name: trimmed, exerciseIDs: entries.map(\.exercise.id)))
                    dismiss()
                } label: {
                    Text("Save").type(16, .semibold).frame(minWidth: Metric.touch, minHeight: Metric.touch, alignment: .trailing)
                }
                .disabled(trimmed.isEmpty || entries.isEmpty)
                .opacity(trimmed.isEmpty || entries.isEmpty ? 0.35 : 1)
            }
            .buttonStyle(.quiet)
            .padding(.horizontal, Metric.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TextField("Workout name", text: $name, prompt: Text("Workout name").foregroundStyle(Palette.placeholder))
                        .type(28, .semibold, em: -0.02)
                        .focused($nameIsFocused)
                        .submitLabel(.done)
                        .padding(.top, 8)
                    BodyMap(exercises: entries.map(\.exercise), height: 170).padding(.top, 14)
                    if !entries.isEmpty {
                        SectionLabel(Format.exercises(entries.count)).padding(.top, 16).padding(.bottom, 4)
                    }
                    ReorderList(items: entries) { from, to in
                        entries.insert(entries.remove(at: from), at: to)
                    } delete: { entry in
                        withAnimation(.snappy) { entries.removeAll { $0.id == entry.id } }
                    } name: { $0.exercise.name } row: { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.exercise.name).type(16, .medium)
                            Text(entry.exercise.summary).type(13).foregroundStyle(Palette.secondary)
                        }
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                        .contentShape(.rect)
                    }
                    Button { isPicking = true } label: {
                        HStack(spacing: 10) { Icon("plus", size: 14).frame(width: 20); Text("Add exercise").type(16, .medium) }
                            .foregroundStyle(Palette.secondary)
                            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    }
                    .buttonStyle(.quiet)
                    if let workout {
                        Button { deleting = DoomedWorkout(workout) } label: {
                            Text("Delete workout").type(16, .medium).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, minHeight: 54)
                        }
                        .buttonStyle(.quiet)
                        .padding(.top, 24)
                        .confirmsDeletion(of: $deleting) { dismiss() }
                    }
                }
                .padding(.horizontal, Metric.margin)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .onAppear {
            if let workout, entries.isEmpty { entries = workout.exerciseIDs.compactMap { app.catalog[$0] }.map(Entry.init) }
            if workout == nil { nameIsFocused = true }
        }
        .sheet(isPresented: $isPicking) {
            PickerSheet { entries += $0.map(Entry.init) }
        }
    }
}

extension Exercise {
    /// The line under an exercise's name: its muscles, or that it is cardio.
    var summary: String {
        category == "cardio" ? String(localized: "Cardio") : MuscleGroup.list(primaryMuscles)
    }

    /// "Chest · dumbbell", for telling similar exercises apart.
    var summaryWithEquipment: String {
        let muscle = primaryMuscles.first.flatMap(MuscleGroup.init(slug:))?.name
        return [muscle, Equipment.name(equipment).lowercasedUnlessAcronym].compactMap { $0 }.joined(separator: " · ")
    }
}

enum Equipment {
    static func name(_ slug: String?) -> String {
        switch slug {
        case nil, Exercise.noEquipment: String(localized: "Bodyweight")
        case "ez_bar": String(localized: "EZ bar")
        case "pull_up_bar": String(localized: "Pull-up bar")
        case "assisted_pullup_machine": String(localized: "Assisted pull-up machine")
        case "plyo_box": String(localized: "Box")
        case "ski_erg": String(localized: "Ski erg")
        case "rower": String(localized: "Rowing machine")
        case "plates": String(localized: "Plate")
        case let slug?: String(localized: String.LocalizationValue(slug.replacingOccurrences(of: "_", with: " ").capitalizedFirst))
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedUnlessAcronym: String { dropFirst().first?.isUppercase == true ? self : prefix(1).lowercased() + dropFirst() }
}
