// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Search first, two filters, recent exercises on top, pick several.
struct PickerSheet: View {
    /// The first tap is the answer.
    var picksOne = false
    /// What it opens with in the search field.
    var search = ""
    /// The exercises in the order they were picked, and whether they are to be done in turns.
    let onAdd: (_ exercises: [Exercise], _ asSuperset: Bool) -> Void

    private enum Filter: Identifiable { case muscle, equipment; var id: Self { self } }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var muscle: MuscleGroup?
    @State private var equipment: String?
    @State private var picked: [Exercise] = []
    @State private var filter: Filter?
    @State private var editing: EditorTask?

    private var isSearching: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty || muscle != nil || equipment != nil }

    var body: some View {
        VStack(spacing: 0) {
            searchField.padding(.top, 14)
            HStack(spacing: 22) {
                filterButton(muscle?.name ?? String(localized: "Muscle"), isOn: muscle != nil) { filter = .muscle }
                filterButton(equipment.map { Equipment.name($0) } ?? String(localized: "Equipment"), isOn: equipment != nil) { filter = .equipment }
                Spacer(minLength: 0)
                Button { editing = .new(text) } label: { Icon("plus", size: 17).frame(width: Metric.touch, height: Metric.touch, alignment: .trailing) }
                    .buttonStyle(.quiet)
                    .foregroundStyle(Palette.secondary)
                    .accessibilityLabel(Text("New exercise"))
            }
            .padding(.top, 6)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if isSearching {
                        let found = app.catalog.search(text, muscles: muscle.map { [$0] } ?? [], equipment: equipment.map { [$0] } ?? [])
                        if found.isEmpty {
                            Text("No exercises found").type(15).foregroundStyle(Palette.secondary).padding(.top, 40)
                        }
                        ForEach(found) { row($0) }
                        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty, !app.library.isTaken(exerciseName: name) {
                            Button { editing = .new(name) } label: { SheetRow(icon: "plus", title: String(localized: "Create “\(name)”"), isQuiet: true) }
                                .buttonStyle(.quiet)
                        }
                    } else {
                        let recent = app.library.history.recentExerciseIDs.prefix(6).compactMap { app.catalog[$0] }
                        if !recent.isEmpty {
                            SectionLabel("Recent").padding(.top, 10).padding(.bottom, 4)
                            ForEach(recent) { row($0) }
                            SectionLabel("All").padding(.top, 28).padding(.bottom, 4)
                        }
                        ForEach(app.catalog.search("")) { row($0) }
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.immediately)
            if !picked.isEmpty {
                VStack(spacing: 8) {
                    if picked.count > 1 { Button("Add as superset") { add(asSuperset: true) }.buttonStyle(.wide(.outline)) }
                    Button("Add \(picked.count)") { add() }.buttonStyle(.wide)
                }
                .padding(.top, 12).padding(.bottom, 8)
            }
        }
        .padding(.horizontal, Metric.margin)
        .sheetStyle()
        .haptic(.pick, on: picked.map(\.id))
        .haptic(.pick, on: muscle)
        .haptic(.pick, on: equipment)
        .onAppear { if text.isEmpty { text = search } }
        .sheet(item: $editing) { task in ExerciseEditor(task.exercise, isNew: task.isNew, onSave: pick) }
        .sheet(item: $filter) { filter in
            switch filter {
            case .muscle:
                FilterSheet(title: String(localized: "Muscle"), options: MuscleGroup.allCases.map { ($0, $0.name) }, selection: $muscle)
            case .equipment:
                FilterSheet(title: String(localized: "Equipment"), options: app.catalog.equipment.map { ($0, Equipment.name($0)) }, selection: $equipment)
            }
        }
    }

    private func add(asSuperset: Bool = false) {
        onAdd(picked, asSuperset)
        dismiss()
    }

    private func pick(_ exercise: Exercise) {
        picked.append(exercise)
        if picksOne { add() }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Icon("magnifyingglass", size: 16).frame(width: 20)
            TextField("Search exercises", text: $text,
                      prompt: Text("Search \(app.catalog.exercises.count) exercises").foregroundStyle(Palette.secondary))
                .type(16)
                .foregroundStyle(Palette.primary)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: { Icon("xmark.circle.fill", size: 18).frame(width: Metric.touch, height: Metric.touch) }
                    .accessibilityLabel(Text("Clear"))
                    .padding(.trailing, -12)
            }
        }
        .foregroundStyle(Palette.secondary)
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(Palette.control, in: .rect(cornerRadius: 14, style: .continuous))
    }

    private func filterButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) { Text(title).type(15, .medium); Icon("chevron.down", size: 10) }
                .foregroundStyle(isOn ? Palette.primary : Palette.secondary)
                .frame(minHeight: Metric.touch)
        }
        .buttonStyle(.quiet)
    }

    private func row(_ exercise: Exercise) -> some View {
        let isOn = picked.contains { $0.id == exercise.id }
        return Button {
            if isOn { picked.removeAll { $0.id == exercise.id } } else { pick(exercise) }
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name).type(16, .medium)
                    Text(exercise.summaryWithEquipment).type(13).foregroundStyle(Palette.secondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !picksOne { SelectionMark(isOn: isOn) }
            }
            .padding(.vertical, 8)
            .frame(minHeight: 58)
            .hairline()
        }
        .buttonStyle(.quiet)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One choice from a list, or none.
struct FilterSheet<Value: Hashable>: View {
    let title: String
    let options: [(value: Value, name: String)]
    /// What no choice is called. Nil when there has to be one.
    let none: String?
    @Binding var selection: Value?
    @Environment(\.dismiss) private var dismiss

    init(title: String, options: [(Value, String)], none: String? = String(localized: "All"), selection: Binding<Value?>) {
        self.title = title
        self.none = none
        self.options = options.map { (value: $0.0, name: $0.1) }
        _selection = selection
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(title).type(22, .semibold, em: -0.01).padding(.top, 18).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
                if let none { row(none, nil) }
                ForEach(options, id: \.value) { row($0.name, $0.value) }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .sheetStyle([.fraction(0.7), .large])
    }

    private func row(_ name: String, _ value: Value?) -> some View {
        Button {
            selection = value
            dismiss()
        } label: {
            HStack {
                Text(name).type(16, .medium).frame(maxWidth: .infinity, alignment: .leading)
                if selection == value { Icon("checkmark", size: 16) }
            }
            .frame(minHeight: 54)
            .hairline()
        }
        .buttonStyle(.quiet)
        .accessibilityAddTraits(selection == value ? .isSelected : [])
    }
}
