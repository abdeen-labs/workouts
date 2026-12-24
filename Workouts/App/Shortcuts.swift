// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import AppIntents
import Foundation

/// What the app does from Shortcuts, Siri and the Action button.
struct WorkoutsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartWorkoutIntent(), phrases: [
            "Start my workout in \(.applicationName)", "Start a workout in \(.applicationName)", "Start \(\.$workout) in \(.applicationName)",
        ], shortTitle: "Start workout", systemImageName: "dumbbell")
        AppShortcut(intent: LogNextSetIntent(), phrases: [
            "Log my set in \(.applicationName)", "Log a set in \(.applicationName)",
        ], shortTitle: "Log next set", systemImageName: "checkmark")
        AppShortcut(intent: SkipRestIntent(), phrases: [
            "Skip my rest in \(.applicationName)", "Skip rest in \(.applicationName)",
        ], shortTitle: "Skip rest", systemImageName: "forward.end")
    }

    static let shortcutTileColor = ShortcutTileColor.orange
}

struct WorkoutEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout"
    static let defaultQuery = WorkoutQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct WorkoutQuery: EntityStringQuery {
    @MainActor private var all: [WorkoutEntity] { (AppModel.current?.library.workouts ?? []).map { WorkoutEntity(id: $0.id, name: $0.name) } }

    @MainActor func entities(for ids: [UUID]) async throws -> [WorkoutEntity] { all.filter { ids.contains($0.id) } }
    @MainActor func entities(matching text: String) async throws -> [WorkoutEntity] { all.filter { $0.name.localizedStandardContains(text) } }
    @MainActor func suggestedEntities() async throws -> [WorkoutEntity] { all }
}

/// Why a shortcut did nothing.
enum ShortcutProblem: Error, CustomLocalizedStringResourceConvertible {
    case closed, noWorkout, noNumbers

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .closed: "Open Workouts first."
        case .noWorkout: "No workout is running."
        case .noNumbers: "There are no numbers from last time for this set."
        }
    }
}

struct StartWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Start workout"
    static let description = IntentDescription("Starts what's planned for today, or the workout you choose.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Workout", description: "Today's if you leave it empty.") var workout: WorkoutEntity?

    static var parameterSummary: some ParameterSummary { Summary("Start \(\.$workout)") }

    @MainActor func perform() async throws -> some IntentResult {
        guard let app = AppModel.current else { throw ShortcutProblem.closed }
        // One that is running is on the screen now.
        guard app.engine == nil else { return .result() }
        if let workout = app.library.workout(workout?.id) {
            app.begin(workout)
        } else if let plan = app.library.openPlans(on: app.today).first(where: { !$0.isRest }) {
            app.begin(plan)
        } else {
            throw $workout.needsValueError("Which workout?")
        }
        return .result()
    }
}

struct LogNextSetIntent: AppIntent {
    static let title: LocalizedStringResource = "Log next set"
    static let description = IntentDescription("Logs the next set with the numbers from last time.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let engine = AppModel.current?.engine else { throw ShortcutProblem.noWorkout }
        let state = WorkoutAttributes.ContentState(engine)
        guard let set = state.loggable, engine.logPlaceholder(row: set.row, of: engine.current) else { throw ShortcutProblem.noNumbers }
        return .result(dialog: "Logged \(state.exercise), \(set.values).")
    }
}
