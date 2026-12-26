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
                    ContentUnavailableView("Couldn't open your workouts", systemImage: "exclamationmark.triangle", description: Text(failure))
                } else {
                    Palette.background.ignoresSafeArea()
                }
            }
            .preferredColorScheme(.dark)
            .tint(Palette.primary)
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: SampleData.chosen)) { _ in reopen() }
            #endif
        }
        .onChange(of: phase) {
            guard phase == .active, let app else { return }
            app.refreshDay()
            Task { await app.syncHealth() }
            Task { await app.syncNotifications() }
        }
    }

    #if DEBUG
    /// Shows the log that was just picked in Settings.
    private func reopen() {
        // A sheet would stay up without the screen it came from.
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard let root = windows.first?.rootViewController else { return }
        root.dismiss(animated: true) {
            if let app { SampleData.retired.append(app) }
            app = nil
            Task {
                do { app = try Self.open() } catch { failure = error.localizedDescription }
            }
        }
    }
    #endif

    private static func open() throws -> AppModel? {
        // Unit tests bring their own data.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return nil }
        #if DEBUG
        if let demo = try DebugLaunch.model() ?? SampleData.model() {
            demo.answerButtons()
            WidgetWriter.follow(demo)
            ReminderWriter.follow(demo)
            return demo
        }
        #endif
        let app = AppModel(container: try Store.container(), catalog: try Catalog.bundled(), defaults: .standard, presence: WorkoutPresence(),
                           health: HealthWriter(), heart: HeartMonitor(), keys: .app, folder: .applicationSupportDirectory)
        app.answerButtons()
        WidgetWriter.follow(app)
        ReminderWriter.follow(app)
        return app
    }
}
