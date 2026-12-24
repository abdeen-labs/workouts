// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// What the widgets are given, and what they and Shortcuts may start.
@MainActor @Suite struct WidgetTests {
    let world = World(at("2026-12-19", 18))
    let ids = ["incline-db-press", "bicep-curl"]

    @Test func aPlannedDayTurnsOverAtMidnight() throws {
        let app = world.app(), upper = app.library.saveWorkout(nil, name: "Upper", exercises: ExerciseList(ids))
        let plan = try #require(app.library.plan(upper, on: app.today))
        app.library.plan(nil, on: day("2026-12-20"))
        app.library.plan(upper, on: day("2026-12-22"))
        let content = WidgetWriter.Content(app), snapshot = content.snapshot

        let today = try #require(snapshot.on(day("2026-12-19")).card)
        #expect(today.state == .planned && today.plan == plan.id && today.title == "Upper" && today.length == nil)
        #expect(snapshot.on(day("2026-12-20")).card?.state == .rest)
        #expect(snapshot.on(day("2026-12-21")).card == nil)
        #expect(snapshot.on(day("2026-12-22")).card?.title == "Upper")
        // Every picture it names is drawn.
        #expect(snapshot.pictures == Set(content.pictures.keys) && snapshot.pictures.count == 2)
        // What it says survives the file.
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try snapshot.write(folder)
        #expect(WidgetSnapshot.read(folder) == snapshot)
    }

    @Test func aRunningWorkoutStaysPastMidnightAndADoneOneCounts() throws {
        let app = world.app(), upper = app.library.saveWorkout(nil, name: "Upper", exercises: ExerciseList(ids))
        app.begin(upper)
        let engine = try #require(app.engine), first = engine.current
        #expect(WidgetWriter.Content(app).snapshot.on(day("2026-12-20")).card?.state == .running)

        engine.enter(.weight, 60, row: first.rows[0].id, of: first)
        engine.enter(.reps, 10, row: first.rows[0].id, of: first)
        world.advance(1800)
        app.endWorkout()
        let snapshot = WidgetWriter.Content(app).snapshot, today = snapshot.on(app.today)
        #expect(today.card?.state == .done && today.card?.length == "30 min")
        #expect(today.log.currentStreak() == 1)
        // The day after, it still counts, and the day after that it is broken.
        #expect(snapshot.on(day("2026-12-20")).log.currentStreak() == 1 && snapshot.on(day("2026-12-20")).card == nil)
        #expect(snapshot.on(day("2026-12-21")).log.currentStreak() == 0)
    }

    @Test func startingFromOutside() throws {
        let app = world.app(), upper = app.library.saveWorkout(nil, name: "Upper", exercises: ExerciseList(ids))
        let tomorrow = try #require(app.library.plan(upper, on: day("2026-12-20")))
        app.begin(tomorrow)
        #expect(app.engine == nil)
        let plan = try #require(app.library.plan(upper, on: app.today))
        // The one that is planned is used up instead of a second one being added.
        app.begin(upper)
        #expect(app.engine?.session.planItemID == plan.id && app.library.openPlans(on: app.today).isEmpty)
        // Nothing is started over one that runs.
        let running = app.engine?.session.id
        app.begin(upper)
        #expect(app.engine?.session.id == running && app.library.openPlans(on: app.today).isEmpty)
    }
}
