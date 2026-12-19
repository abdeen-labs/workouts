// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The user's workouts: make one, change one, delete one. Planning them happens on Today.
struct WorkoutsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var building: BuilderTask?

    var body: some View {
        let workouts = app.library.workouts
        VStack(alignment: .leading, spacing: 0) {
            if workouts.isEmpty {
                title.padding(.horizontal, Metric.margin)
                Message(title: "No workouts yet", detail: "Give one a name and pick its exercises.") {
                    Button("New workout") { building = .new }.buttonStyle(.wide(.outline))
                }
                .padding(.horizontal, Metric.margin).padding(.bottom, 16)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        title.padding(.bottom, 14)
                        ForEach(workouts) { workout in
                            WorkoutRow(workout: workout, name: workout.name, detail: detail(workout)) { building = .edit(workout) }
                        }
                        Button { building = .new } label: { SheetRow(icon: "plus", title: String(localized: "New workout"), isQuiet: true) }
                            .buttonStyle(.quiet)
                    }
                    .padding(.horizontal, Metric.margin)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.top, 8)
        .background(Palette.background)
        .fullScreenCover(item: $building) { BuilderView(workout: $0.workout) { _ in } }
    }

    private var title: some View {
        Text("Workouts").type(30, .semibold, em: -0.02).accessibilityAddTraits(.isHeader)
    }

    private func detail(_ workout: Workout) -> String {
        [Format.exercises(workout.exerciseIDs.count), app.library.status(of: workout)].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct WorkoutRow: View {
    let workout: Workout
    /// Copied, so a row on its way out does not read a deleted workout.
    let name: String
    let detail: String
    let edit: () -> Void
    /// Kept by the row, so the question points at it.
    @State private var deleting: DoomedWorkout?

    var body: some View {
        Button(action: edit) {
            SheetRow(title: name, detail: detail) { RowValue() }
        }
        .buttonStyle(.quiet)
        .swipeToDelete("Delete workout", asksFirst: true) { deleting = DoomedWorkout(workout) }
        .confirmsDeletion(of: $deleting)
    }
}

/// What the builder is opened for. The id is copied, so nothing asks a deleted workout for it.
struct BuilderTask: Identifiable {
    let id: String
    let workout: Workout?
    @MainActor static let new = BuilderTask(id: "new", workout: nil)
    @MainActor static func edit(_ workout: Workout) -> BuilderTask { BuilderTask(id: workout.id.uuidString, workout: workout) }
}

/// A workout that is about to go, once the user says yes. The name is copied for the same reason.
struct DoomedWorkout {
    let workout: Workout
    let name: String
    @MainActor init(_ workout: Workout) { self.workout = workout; name = workout.name }
}

extension View {
    func confirmsDeletion(of doomed: Binding<DoomedWorkout?>, then: @escaping () -> Void = {}) -> some View {
        modifier(DeletionQuestion(doomed: doomed, then: then))
    }
}

private struct DeletionQuestion: ViewModifier {
    @Binding var doomed: DoomedWorkout?
    let then: () -> Void
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.confirmationDialog("Delete \(doomed?.name ?? "")?", isPresented: Binding { doomed != nil } set: { if !$0 { doomed = nil } },
                                   titleVisibility: .visible, presenting: doomed) { doomed in
            Button("Delete workout", role: .destructive) {
                withAnimation(.snappy) { app.library.delete(doomed.workout) }
                then()
            }
        } message: { _ in
            Text("It also leaves any day it is planned for. What you have already logged stays.")
        }
    }
}

extension Library {
    /// "Planned for tomorrow", or when it was last done.
    func status(of workout: Workout) -> String? {
        let planned = plans.keys.filter { $0 >= today }.sorted().first { openPlans(on: $0).contains { $0.workoutID == workout.id } }
        guard let planned else { return history.last(workoutID: workout.id).map { Format.lastDone($0.day, today: today) } }
        return switch today.days(until: planned) {
        case 0: String(localized: "Planned for today")
        case 1: String(localized: "Planned for tomorrow")
        case 2...6: String(localized: "Planned for \(planned.date().formatted(.dateTime.weekday(.wide)))")
        default: String(localized: "Planned for \(Format.dayAndMonth(planned))")
        }
    }
}
