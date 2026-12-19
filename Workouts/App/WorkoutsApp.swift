// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftData
import SwiftUI

@main
struct WorkoutsApp: App {
    @State private var app: AppModel?
    @State private var failure: String?
    @Environment(\.scenePhase) private var phase

    /// Opens the store here and not in a view, because a Live Activity button can launch the app without a window.
    init() {
        do {
            _app = State(initialValue: try Self.open())
        } catch {
            _failure = State(initialValue: error.localizedDescription)
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let app {
                    #if DEBUG
                    DebugStage { RootView() }.environment(app)
                    #else
                    RootView().environment(app)
                    #endif
                } else if let failure {
                    ContentUnavailableView("Could not open your workouts", systemImage: "exclamationmark.triangle", description: Text(failure))
                } else {
                    Palette.background.ignoresSafeArea()
                }
            }
            .preferredColorScheme(.dark)
            .tint(Palette.primary)
        }
        .onChange(of: phase) { if phase == .active { app?.refreshDay() } }
    }

    private static func open() throws -> AppModel? {
        // Unit tests bring their own data.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return nil }
        #if DEBUG
        if let demo = try DebugLaunch.model() { return demo }
        #endif
        let app = AppModel(container: try Store.container(), catalog: try Catalog.bundled(), defaults: .standard, presence: WorkoutPresence(),
                           health: HealthWriter(), keys: .app, folder: .applicationSupportDirectory)
        app.answerLiveActivity()
        return app
    }
}
