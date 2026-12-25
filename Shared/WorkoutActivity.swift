// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import ActivityKit
import AppIntents
import Foundation

/// What the Lock Screen and the Dynamic Island show while a workout runs.
struct WorkoutAttributes: ActivityAttributes {
    let sessionID: UUID
    let startedAt: Date

    struct ContentState: Codable, Hashable {
        /// Every case holds dates, so the system draws the running time and nothing has to be sent each second.
        enum Timer: Codable, Hashable {
            case rest(start: Date, end: Date)
            case paused(remaining: Int, fraction: Double)
            /// A hold or a cardio segment being timed.
            case clock(Date)
            /// Nothing is being timed but the workout itself.
            case workout
        }

        struct Loggable: Codable, Hashable {
            let row: UUID
            /// "9 × 60"
            let values: String
        }

        var exercise: String
        /// "Set 2 of 3"
        var position: String
        var timer: Timer
        /// "9 × 60", for the set that comes next.
        var lastTime: String?
        /// Set only when last time's numbers can be entered as they are.
        var loggable: Loggable?
    }
}

/// The app sets these at launch. The buttons of its Live Activity and its widgets run in the app's process.
@MainActor
enum WorkoutActions {
    static var start: ((UUID) -> Void)?
    static var log: ((UUID) -> Void)?
    static var skipRest: (() -> Void)?
}

/// Enters last time's numbers for one set. It names the set, so a second tap, or one on an old screen, does nothing.
struct LogSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log set"
    static let isDiscoverable = false

    @Parameter(title: "Set") var row: String

    init() {}
    init(row: UUID) { self.row = row.uuidString }

    @MainActor func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: row) { WorkoutActions.log?(id) }
        return .result()
    }
}

struct SkipRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Skip rest"

    @MainActor func perform() async throws -> some IntentResult {
        WorkoutActions.skipRest?()
        return .result()
    }
}

/// Opens the app and starts what is planned. It names the plan, so a tap on an old widget only opens the app.
struct StartPlanIntent: AppIntent {
    static let title: LocalizedStringResource = "Start workout"
    static let isDiscoverable = false
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Workout") var plan: String

    init() {}
    init(plan: UUID) { self.plan = plan.uuidString }

    @MainActor func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: plan) { WorkoutActions.start?(id) }
        return .result()
    }
}
