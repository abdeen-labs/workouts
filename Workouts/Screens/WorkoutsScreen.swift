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
                title.padding(.horizontal, Metric.margin).padding(.top, 8)
                Message(title: "No workouts yet", detail: "Create a workout and add your exercises.") {
                    Button("New workout") { building = .new }.buttonStyle(.wide(.outline))
                }
                .padding(.horizontal, Metric.margin).padding(.bottom, 16)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            title
                            Spacer()
                            Button { building = .new } label: {
                                Icon("plus", size: 17).frame(width: Metric.touch, height: Metric.touch).background(Palette.sheet, in: .circle)
                            }
                            .buttonStyle(.quiet)
                            .accessibilityLabel(Text("New workout"))
                        }
                        .padding(.bottom, 8)
                        ForEach(workouts) { workout in
                            WorkoutCard(workout: workout, name: workout.name, status: app.library.status(of: workout),
                                        exercises: workout.exercises.filter { app.catalog[$0] != nil }) { building = .edit(workout) }
                        }
                    }
                    .padding(.horizontal, Metric.margin)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
        }
        .background(Palette.background)
        .fullScreenCover(item: $building) { BuilderView(workout: $0.workout) { _ in } }
    }

    private var title: some View {
        Text("Workouts").type(30, .semibold, em: -0.02).accessibilityAddTraits(.isHeader)
    }
}

private struct WorkoutCard: View {
    let workout: Workout
    /// Copied, so a card on its way out does not read a deleted workout.
    let name: String
    let status: String?
    let exercises: ExerciseList
    let edit: () -> Void
    @State private var isDeleting = false
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(action: edit) { 
            WorkoutFace(name: name, status: status, exercises: exercises.ids.compactMap { app.catalog[$0] },
                        lines: WorkoutFace.Line.all(exercises) { app.catalog[$0]?.name ?? $0 })
        }
            .buttonStyle(.quiet)
            .swipeToDelete("Delete workout", radius: WorkoutFace.radius, isAsking: $isDeleting) { withAnimation(.snappy) { app.library.delete(workout) } }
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
        content.alert("Delete \(doomed?.name ?? "")?", isPresented: Binding { doomed != nil } set: { if !$0 { doomed = nil } }, presenting: doomed) { doomed in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                withAnimation(.snappy) { app.library.delete(doomed.workout) }
                then()
            }
        } message: { _ in
            Text("This will also remove it from any scheduled days. Your past workout history won't be affected.")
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
        default: String(localized: "Planned for \(Format.dayAndMonth(planned, today: today))")
        }
    }
}
