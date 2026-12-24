// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Rest day or a new workout, then the user's own.
struct AddSheet: View {
    let day: DayKey
    /// The plan to replace, or nil to add.
    var replacing: PlanItem?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var building: BuilderTask?
    @State private var deleting: DoomedWorkout?

    private var library: Library { app.library }

    /// A rest day and a workout cannot share a day.
    private var canRest: Bool {
        library.history.sessions(on: day).isEmpty && library.openPlans(on: day).allSatisfy { $0.id == replacing?.id }
            && replacing?.isRest != true
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(Format.longDay(day, today: app.today)).type(22, .semibold, em: -0.01).padding(.top, 18).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                let side = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                side {
                    if canRest { tile("moon", "Rest day") { choose(nil) } }
                    tile("plus", "New workout") { building = .new }
                }
                ForEach(library.workoutsByLastDone) { workout in
                    Button { choose(workout) } label: {
                        WorkoutFace(name: workout.name, status: library.status(of: workout),
                                    exercises: workout.exerciseIDs.compactMap { app.catalog[$0] }, isCompact: true)
                    }
                    .buttonStyle(.quiet)
                    .contentShape(.contextMenuPreview, .rect(cornerRadius: WorkoutFace.radius, style: .continuous))
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { building = .edit(workout) }
                        Button("Delete", systemImage: "trash", role: .destructive) { deleting = DoomedWorkout(workout) }
                    }
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .sheetStyle([.fraction(0.7), .large])
        .fullScreenCover(item: $building) { task in
            BuilderView(workout: task.workout) { if task.workout == nil { choose($0) } }
        }
        .confirmsDeletion(of: $deleting)
    }

    private func tile(_ icon: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Icon(icon, size: 18).frame(width: 20)
                Text(title).type(16, .medium)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Palette.control, in: .rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.quiet(.press))
    }

    private func choose(_ workout: Workout?) {
        if let replacing { library.replace(replacing, with: workout) } else { library.plan(workout, on: day) }
        dismiss()
    }
}

/// What a planned card offers: something else, or nothing.
struct ChangePlanSheet: View {
    let item: PlanItem
    let replace: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.isRest ? String(localized: "Rest day") : item.name).type(22, .semibold, em: -0.01).lineLimit(1)
                Text(Format.longDay(item.day, today: app.today)).type(15).foregroundStyle(Palette.secondary)
            }
            .padding(.top, 18).padding(.bottom, 10)
            Button { replace() } label: { SheetRow(icon: "arrow.left.arrow.right", title: String(localized: "Replace")) }.buttonStyle(.quiet)
            Button {
                app.library.remove(item)
                dismiss()
            } label: { SheetRow(icon: "minus.circle", title: String(localized: "Remove")) }.buttonStyle(.quiet)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Metric.margin)
        .sheetStyle([.height(260)])
    }
}
