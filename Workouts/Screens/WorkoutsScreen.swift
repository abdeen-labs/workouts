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
                Message(title: "No workouts yet", detail: "Give one a name and pick its exercises.") {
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
                                        exercises: workout.exerciseIDs.compactMap { app.catalog[$0] }) { building = .edit(workout) }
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

/// A workout's name, when it is due or was last done, what is in it, and the muscles it works.
private struct WorkoutCard: View {
    let workout: Workout
    /// Copied, so a card on its way out does not read a deleted workout.
    let name: String
    let status: String?
    let exercises: [Exercise]
    let edit: () -> Void
    /// Kept by the card, so the question points at it.
    @State private var deleting: DoomedWorkout?
    @Environment(AppModel.self) private var app

    @Environment(\.dynamicTypeSize) private var textSize

    private static let height: CGFloat = 188
    private static let figure: CGFloat = 132

    var body: some View {
        // The largest text needs the whole width.
        let hasFigure = app.media.bodyMap != nil && !textSize.isAccessibilitySize
        let isLegs = BodyMap.crop(MuscleLight.intensities(for: exercises), closeUp: true) == .lower
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        Button(action: edit) {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).type(22, .semibold, em: -0.01).lineLimit(2)
                if let status { Text(status).type(13, digits: true).foregroundStyle(Palette.secondary).padding(.top, 3) }
                Spacer(minLength: 18)
                VStack(alignment: .leading, spacing: 3) {
                    // Four lines at most: the last one counts what did not fit.
                    let shown = exercises.count > 4 ? 3 : exercises.count
                    ForEach(Array(exercises.prefix(shown).enumerated()), id: \.offset) { Text($1.name).lineLimit(1) }
                    if exercises.count > shown { Text("\(exercises.count - shown) more") }
                }
                .type(14, digits: true).foregroundStyle(Palette.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(20)
            .padding(.trailing, hasFigure ? Self.figure : 0)
            .frame(maxWidth: .infinity, minHeight: hasFigure ? Self.height : nil, alignment: .leading)
            .background(alignment: isLegs ? .topTrailing : .bottomTrailing) {
                if hasFigure {
                    // It runs off the edge of the card, so it does not look cut: a torso at the bottom, legs at both ends.
                    BodyMap(exercises: exercises, height: isLegs ? Self.height * 1.2 : Self.height - 14, closeUp: true)
                        .frame(width: Self.figure).padding(.trailing, 14).accessibilityHidden(true)
                }
            }
            .background(Palette.sheet)
            .clipShape(shape)
            .contentShape(shape)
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
