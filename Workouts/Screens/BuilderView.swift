// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// A workout is a name and its exercises, some of them as supersets. The rest after a set belongs to the exercise, in every workout.
struct BuilderView: View {
    let workout: Workout?
    let onSave: (Workout) -> Void

    private struct Entry: Identifiable { let id = UUID(); let exercise: Exercise }
    /// One exercise, or a superset, which moves as a whole.
    private struct Block: Identifiable {
        let entries: [Entry]
        var id: UUID { entries[0].id }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var groups: [[Entry]] = []
    @State private var isPicking = false
    @State private var isImporting = false
    /// Workouts made from a list, each checked and saved in turn. The first of them is the one on screen.
    @State private var drafts: [WorkoutDraft] = []
    @State private var draftCount = 0
    @State private var missing: [String] = []
    @State private var editing: EditorTask?
    @State private var shown: Exercise?
    /// Chosen here and not saved yet, by exercise.
    @State private var rests: [String: Int] = [:]
    @State private var firstSaved: Workout?
    @State private var saves = 0
    @State private var deleting: DoomedWorkout?
    /// The name the app came up with. It follows the exercises until the user types another.
    @State private var suggestion = ""
    @FocusState private var nameIsFocused: Bool

    init(workout: Workout?, onSave: @escaping (Workout) -> Void) {
        self.workout = workout
        self.onSave = onSave
        _name = State(initialValue: workout?.name ?? "")
    }

    private var entries: [Entry] { groups.flatMap { $0 } }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Text("Cancel").type(16).foregroundStyle(Palette.secondary).frame(minWidth: Metric.touch, minHeight: Metric.touch, alignment: .leading)
                }
                Spacer()
                if draftCount > 1 {
                    Text("\(draftCount - drafts.count + 1) of \(draftCount)").type(15, digits: true).foregroundStyle(Palette.secondary)
                    Spacer()
                }
                Button(action: save) {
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
                    ReorderList(items: groups.map(Block.init)) { from, to in
                        groups.insert(groups.remove(at: from), at: to)
                    } delete: { block in
                        remove(block.entries[0])
                    } canDelete: { $0.entries.count == 1 } name: { $0.entries.map(\.exercise.name).formatted(.list(type: .and, width: .narrow)) } row: { block in
                        SupersetRows(items: block.entries, delete: remove) { entry in
                            Menu { menu(for: entry) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.exercise.name).type(16, .medium)
                                    Text(entry.exercise.summary).type(13).foregroundStyle(Palette.secondary)
                                }
                                .multilineTextAlignment(.leading)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.quiet)
                        }
                    }
                    if !missing.isEmpty {
                        SectionLabel(String(localized: "Not in the app")).padding(.top, 24).padding(.bottom, 4)
                        ForEach(missing, id: \.self) { name in
                            Button { editing = .new(name) } label: {
                                SheetRow(title: name) { Text("Create").type(15, .medium).foregroundStyle(Palette.secondary) }
                            }
                            .buttonStyle(.quiet)
                        }
                    }
                    if entries.isEmpty {
                        VStack(spacing: 10) {
                            Button("Add exercises") { isPicking = true }.buttonStyle(.wide)
                            if app.coach.isReady { Button("From a list or screenshot") { isImporting = true }.buttonStyle(.wide(.outline)) }
                        }
                        .padding(.top, 24)
                    } else {
                        addButton
                    }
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
            // The next one starts at its top.
            .id(drafts.count)
        }
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .haptic(.success, on: saves)
        .haptic(on: draftCount) { $1 > 0 ? .success : nil }
        .onAppear {
            if let workout, groups.isEmpty { show(workout.exercises) }
        }
        .onChange(of: entries.map(\.exercise.id)) { suggestName() }
        .sheet(isPresented: $isPicking) {
            PickerSheet { exercises, asSuperset in
                let new = exercises.map { Entry(exercise: $0) }
                groups += asSuperset ? [new] : new.map { [$0] }
            }
        }
        .sheet(item: $editing) { task in
            ExerciseEditor(task.exercise, isNew: task.isNew) { saved in
                if task.isNew {
                    missing.removeAll { $0.capitalizedFirst == task.exercise.name }
                    groups.append([Entry(exercise: saved)])
                } else {
                    // An entry keeps the exercise as it was picked.
                    groups = groups.map { $0.map { $0.exercise.id == saved.id ? Entry(exercise: saved) : $0 } }
                }
            }
        }
        .sheet(item: $shown) { FormSheet(exercise: $0) }
        .sheet(isPresented: $isImporting) {
            ImportSheet {
                drafts = $0
                draftCount = $0.count
                showDraft()
            }
        }
    }

    private var addButton: some View {
        Button { isPicking = true } label: {
            HStack(spacing: 10) { Icon("plus", size: 14).frame(width: 20); Text("Add exercise").type(16, .medium) }
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        }
        .buttonStyle(.quiet)
    }

    /// What can be done with an exercise besides dragging and swiping it.
    @ViewBuilder private func menu(for entry: Entry) -> some View {
        if let i = groups.firstIndex(where: { $0.contains { $0.id == entry.id } }), let member = groups[i].firstIndex(where: { $0.id == entry.id }) {
            if entry.exercise.hasForm { Button("How to do it", systemImage: "info.circle") { shown = entry.exercise } }
            SupersetButtons(above: i > 0 ? groups[i - 1].last?.exercise.name : nil, below: i + 1 < groups.count ? groups[i + 1].first?.exercise.name : nil,
                            isInSuperset: groups[i].count > 1) { change in
                withAnimation(.snappy) {
                    switch change {
                    case .joinAbove: groups.joinNext(i - 1)
                    case .joinBelow: groups.joinNext(i)
                    case .separate: groups.separate(i, member)
                    }
                }
            }
            if let own = app.library.ownExercises.first(where: { $0.id == entry.exercise.id }) {
                Button("Edit exercise", systemImage: "pencil") { editing = .edit(own) }
            }
            let id = entry.exercise.id, rest = rests[id] ?? app.library.restLength(for: id)
            Picker("Rest", systemImage: "timer", selection: Binding { rest } set: { rests[id] = $0 }) {
                ForEach(RestTimer.choices(with: rest), id: \.self) { Text(verbatim: Format.clock($0)) }
            }
            .pickerStyle(.menu)
            Button("Remove", systemImage: "trash") { remove(entry) }
        }
    }

    /// So that a new workout can be saved as soon as it has exercises. What the user typed is left alone, also when it is empty again.
    private func suggestName() {
        guard workout == nil, draftCount == 0, !nameIsFocused, trimmed == suggestion else { return }
        suggestion = WorkoutName.suggested(for: entries.map(\.exercise), taken: app.library.workouts.map(\.name)) ?? ""
        name = suggestion
    }

    private func remove(_ entry: Entry) {
        guard let i = groups.firstIndex(where: { $0.contains { $0.id == entry.id } }), let member = groups[i].firstIndex(where: { $0.id == entry.id }) else { return }
        withAnimation(.snappy) { groups.remove(i, member) }
    }

    private func show(_ list: ExerciseList) {
        groups = list.groups.map { $0.compactMap { app.catalog[$0] }.map { Entry(exercise: $0) } }.filter { !$0.isEmpty }
    }

    private func showDraft() {
        guard let draft = drafts.first else { return }
        // A name the user had already typed stays.
        if drafts.count < draftCount || trimmed.isEmpty { name = draft.name }
        show(draft.exercises)
        missing = draft.missing
    }

    private func save() {
        let saved = app.library.saveWorkout(workout, name: trimmed, exercises: ExerciseList(groups: groups.map { $0.map(\.exercise.id) }))
        for (id, seconds) in rests { app.library.setRestLength(seconds, for: id) }
        rests = [:]
        firstSaved = firstSaved ?? saved
        saves += 1
        guard drafts.count > 1 else { return close() }
        withAnimation(.snappy) {
            drafts.removeFirst()
            showDraft()
        }
    }

    /// Whoever opened this gets the first one that was saved, also when the rest is canceled.
    private func close() {
        if let firstSaved { onSave(firstSaved) }
        dismiss()
    }
}

/// The exercises of one block, with a line at the side when they are a superset.
struct SupersetRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    /// Each of several is swiped on its own. A single one is swiped by the list it is in.
    let delete: (Item) -> Void
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                row(item)
                    .swipeToDelete("Remove", isEnabled: items.count > 1) { delete(item) }
                    .padding(.leading, items.count > 1 ? 14 : 0)
                    .background {
                        if items.count > 1 { SupersetBar(isFirst: i == 0, isLast: i == items.count - 1).padding(.top, i == 0 ? 8 : 0).padding(.bottom, i == items.count - 1 ? 8 : 0) }
                    }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(items.count > 1 ? Text("Superset") : Text(verbatim: ""))
    }
}

/// Making and undoing supersets, in the menu of an exercise.
struct SupersetButtons: View {
    enum Change { case joinAbove, joinBelow, separate }
    /// The names of its neighbors.
    let above: String?
    let below: String?
    let isInSuperset: Bool
    let perform: (Change) -> Void

    var body: some View {
        if let above { Button("Superset with \(above)", systemImage: "arrow.up") { perform(.joinAbove) } }
        if let below { Button("Superset with \(below)", systemImage: "arrow.down") { perform(.joinBelow) } }
        if isInSuperset { Button("Take out of superset", systemImage: "scissors") { perform(.separate) } }
    }
}

extension Exercise {
    /// The line under an exercise's name: its muscles, or that it is cardio.
    var summary: String {
        if category == "cardio" { return String(localized: "Cardio") }
        // One of the user's own can have no muscles.
        return primaryMuscles.isEmpty ? Equipment.name(equipment) : MuscleGroup.list(primaryMuscles)
    }

    /// "Chest · dumbbell", for telling similar exercises apart.
    var summaryWithEquipment: String {
        let equipment = Equipment.name(equipment)
        guard let muscle = primaryMuscles.first.flatMap(MuscleGroup.init(slug:))?.name else { return equipment }
        return "\(muscle) · \(equipment.lowercasedUnlessAcronym)"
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
