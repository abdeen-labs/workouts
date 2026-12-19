// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Rest day, then the user's workouts, then a new one.
struct AddSheet: View {
    let day: DayKey
    /// The plan to replace, or nil to add.
    var replacing: PlanItem?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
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
            VStack(alignment: .leading, spacing: 0) {
                Text(Format.longDay(day)).type(22, .semibold, em: -0.01).padding(.top, 18).accessibilityAddTraits(.isHeader)
                if canRest {
                    Button { choose(nil) } label: { SheetRow(icon: "moon", title: String(localized: "Rest day")) }
                        .buttonStyle(.quiet).padding(.top, 10)
                }
                if !library.workouts.isEmpty {
                    SectionLabel("Workouts").padding(.top, canRest ? 28 : 22).padding(.bottom, 4)
                }
                ForEach(library.workoutsByLastDone) { workout in
                    Button { choose(workout) } label: { SheetRow(title: workout.name, detail: library.status(of: workout)) }
                        .buttonStyle(.quiet)
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { building = .edit(workout) }
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = DoomedWorkout(workout) }
                        }
                }
                Button { building = .new } label: { SheetRow(icon: "plus", title: String(localized: "New workout"), isQuiet: true) }
                    .buttonStyle(.quiet)
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheetStyle([.fraction(0.7), .large])
        .fullScreenCover(item: $building) { task in
            BuilderView(workout: task.workout) { if task.workout == nil { choose($0) } }
        }
        .confirmsDeletion(of: $deleting)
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
                Text(Format.longDay(item.day)).type(15).foregroundStyle(Palette.secondary)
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
