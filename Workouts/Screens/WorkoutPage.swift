// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The workout a page is opened for, and the day it is for. Copied, so nothing asks a deleted plan or workout for it.
struct WorkoutTask: Identifiable {
    let id: String
    let name: String
    let exercises: ExerciseList
    let workoutID: UUID?
    /// Set when it is on that day already.
    let planID: UUID?
    let day: DayKey

    @MainActor init(_ item: PlanItem) {
        (id, name, exercises, workoutID, planID, day) = (item.id.uuidString, item.name, item.exercises, item.workoutID, item.id, item.day)
    }

    @MainActor init(_ workout: Workout, day: DayKey) {
        (id, name, exercises, workoutID, planID, self.day) = (workout.id.uuidString, workout.name, workout.exercises, workout.id, nil, day)
    }
}

/// What is in a workout, with what was done last time, before it is started, planned or changed.
struct WorkoutPage: View {
    let task: WorkoutTask
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var building: BuilderTask?
    @State private var shown: Exercise?

    private var library: Library { app.library }

    var body: some View {
        // A day that is over keeps the workout as it was planned.
        let workout = library.workout(task.workoutID), isPast = task.day < app.today
        let name = isPast ? task.name : workout?.name ?? task.name, list = isPast ? task.exercises : workout?.exercises ?? task.exercises
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(name).type(26, .semibold, em: -0.02).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                        if let workout, !isPast {
                            Button { building = .edit(workout) } label: {
                                Text("Edit").type(16, .medium).foregroundStyle(Palette.secondary).frame(minWidth: Metric.touch, minHeight: Metric.touch, alignment: .trailing)
                            }
                            .buttonStyle(.quiet)
                        }
                    }
                    .padding(.top, 10)
                    if let status = workout.flatMap(library.status) { Text(status).type(15, digits: true).foregroundStyle(Palette.secondary) }
                    BodyMap(exercises: list.ids.compactMap { app.catalog[$0] }, height: BodyMap.page).padding(.top, 18).padding(.bottom, 14)
                    ForEach(Array(list.filter { app.catalog[$0] != nil }.groups.enumerated()), id: \.offset) { _, group in
                        ForEach(Array(group.enumerated()), id: \.offset) { i, id in
                            entry(id).padding(.leading, group.count > 1 ? 14 : 0)
                                .background {
                                    if group.count > 1 {
                                        let isLast = i == group.count - 1
                                        SupersetBar(isFirst: i == 0, isLast: isLast).padding(.top, i == 0 ? 8 : 0).padding(.bottom, isLast ? 8 : 0)
                                    }
                                }
                        }
                    }
                }
                .padding(.horizontal, Metric.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            action(workout).padding(.horizontal, Metric.margin).padding(.top, 8).padding(.bottom, 8)
        }
        .sheetStyle()
        .sheet(item: $shown) { FormSheet(exercise: $0) }
        .fullScreenCover(item: $building) { BuilderView(workout: $0.workout) { _ in } }
        // It was deleted while it was edited.
        .onChange(of: workout == nil) { if workout == nil { dismiss() } }
    }

    @ViewBuilder private func entry(_ id: String) -> some View {
        if let exercise = app.catalog[id], exercise.hasForm {
            Button { shown = exercise } label: { row(id, opens: true) }.buttonStyle(.quiet).accessibilityHint(Text("Shows how to do it"))
        } else {
            row(id, opens: false)
        }
    }

    private func row(_ id: String, opens: Bool) -> some View {
        let last = library.history.lastSets(for: id).filter { !$0.isWarmUp }
        let kind = library.history.entries(for: id).last?.exercise.kind
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(app.catalog[id]?.name ?? id).type(16, .medium)
                if let kind, !last.isEmpty {
                    Text(last.map { Format.set($0.values, kind: kind, units: app.settings.units).joinedByHardSpaces }.joined(separator: " · "))
                        .type(14, digits: true).foregroundStyle(Palette.secondary)
                        .accessibilityLabel(Text("Last time \(last.map { Format.set($0.values, kind: kind, units: app.settings.units) }.joined(separator: ", "))"))
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if opens { Icon("chevron.right", size: 12).foregroundStyle(Palette.placeholder) }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .hairline()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func action(_ workout: Workout?) -> some View {
        if DayRules.canStart(task.day, today: app.today), let workout {
            Button("Start") {
                dismiss()
                if let plan = library.openPlans(on: task.day).first(where: { $0.id == task.planID }) { app.begin(plan) } else { app.begin(workout) }
            }
            .buttonStyle(.wide)
        } else if task.day > app.today, task.planID == nil, let workout {
            Button("Add to \(Format.weekday(task.day, today: app.today))") {
                dismiss()
                withAnimation(.snappy) { _ = library.plan(workout, on: task.day) }
            }
            .buttonStyle(.wide)
        }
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
