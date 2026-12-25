// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import HealthKit
import Testing
@testable import Workouts

@MainActor @Suite struct HeartRateTests {
    let world = World(at("2026-12-19", 18))

    /// A monitor the test speaks for.
    final class Monitor: HeartSource {
        private(set) var read: ((HeartReading) -> Void)?
        private(set) var starts: [HealthPlan.Activity] = []
        func start(_ activity: HealthPlan.Activity, at start: Date, _ read: @escaping (HeartReading) -> Void) { self.read = read; starts.append(activity) }
        func end() async -> HKWorkoutBuilder? { read = nil; return nil }
    }

    private func beat(_ engine: SessionEngine, _ bpm: Int, after seconds: TimeInterval) {
        engine.add(HeartReading(date: engine.session.startedAt + seconds, bpm: bpm))
    }

    private func logASet(_ engine: SessionEngine) {
        engine.enter(.weight, 60, row: engine.current.rows[0].id, of: engine.current)
        engine.enter(.reps, 10, row: engine.current.rows[0].id, of: engine.current)
    }

    @Test func onlyWhatWasMeasuredCounts() {
        var heart = HeartRate()
        #expect(heart.isEmpty && heart.average == nil && heart.highest == nil && heart.lowest == nil)
        heart.add(100, at: 0)
        // The same five seconds, then nothing for a while.
        heart.add(110, at: 4.9)
        heart.add(141, at: 60)
        #expect(heart.bpm.count == 13 && heart.average == 126 && heart.highest == 141 && heart.lowest == 110)
        // Bad measurements, and a clock that is off.
        for bpm in [0, -5, 24, 251, .max] { heart.add(bpm, at: 70) }
        heart.add(120, at: -1)
        heart.add(120, at: 1e12)
        #expect(heart.bpm.count == 13)
        #expect(HeartRate(bpm: [90, 300, -1, 80]).bpm == [90, 0, 0, 80])
    }

    @Test func theBarsCoverTheWholeWorkout() {
        var heart = HeartRate()
        for second in stride(from: 0, to: 300, by: 5) { heart.add(100 + second / 10, at: Double(second)) }
        // Ten minutes, of which the second half was not measured.
        let bars = heart.bars(10, over: 600)
        #expect(bars.seconds == 600 && bars.time(of: 0) == 30)
        #expect(bars.ranges[0] == 100...105 && bars.ranges[4] == 124...129 && bars.ranges[5...].allSatisfy { $0 == nil })
        // A finger past the end is on the last one that was measured.
        #expect(bars.nearest(to: 0) == 0 && bars.nearest(to: 0.26) == 2 && bars.nearest(to: 1) == 4)
        // No more bars than measurements, and none without a width or a workout.
        #expect(heart.bars(500, over: 300).ranges.count == 60)
        #expect(heart.bars(0, over: 300).ranges.isEmpty && HeartRate().bars(10, over: 0).ranges.isEmpty)
        #expect(HeartRate().bars(10, over: 600).nearest(to: 0.5) == nil)
    }

    @Test func aMomentBelongsToTheSetThatWasEnteredNext() {
        var press = logged("incline-db-press", [weighted(60, 10), weighted(60, 9)]), row = logged("one-arm-kettlebell-row", [weighted(35, 10)])
        let start = at("2026-12-19", 9)
        press.sets[0].enteredAt = start + 60
        press.sets[1].enteredAt = start + 180
        row.sets[0].enteredAt = start + 400
        let done = session("2026-12-19", [press, row])
        #expect(done.exercise(at: 0)?.id == press.id && done.exercise(at: 180)?.id == press.id)
        #expect(done.exercise(at: 181)?.id == row.id && done.exercise(at: 3000)?.id == row.id)
        // An import does not know when its sets were done.
        #expect(session("2026-12-19", [logged("pull-up", [weighted(nil, 8)])]).exercise(at: 60) == nil)
    }

    @Test func itIsSavedWithTheWorkoutAndSurvivesARelaunch() throws {
        let engine = world.start(world.workout(["incline-db-press"]))
        logASet(engine)
        beat(engine, 118, after: 10)
        let again = try #require(world.relaunch())
        #expect(again.session.heart.highest == 118 && again.pulse == nil)
        beat(again, 130, after: 20)
        // One that arrives late is kept, and is not the newest.
        beat(again, 90, after: 15)
        #expect(again.pulse?.bpm == 130)
        world.advance(60)
        let ending = try #require(again.end())
        #expect(ending.logged.heart.bpm == [0, 0, 118, 90, 130])
        // Correcting a set leaves it alone.
        let exercise = ending.logged.exercises[0]
        #expect(world.library.correct(session: ending.logged.id, exercise: exercise.id, row: exercise.sets[0].id, [.reps: 9]))
        #expect(world.library.history[ending.logged.id]?.heart == ending.logged.heart)
    }

    @Test func anOldReadingIsNotShown() {
        let reading = HeartReading(date: world.now, bpm: 120)
        #expect(reading.isCurrent(at: world.now + 29) && !reading.isCurrent(at: world.now + 31))
    }

    @Test func itIsMeasuredOnlyWhileItIsOnAndAWorkoutRuns() async throws {
        let monitor = Monitor(), app = world.app(heart: monitor)
        let workout = world.workout(["incline-db-press"])
        app.library.reload()
        app.begin(workout)
        #expect(app.engine?.measuresHeart == false && monitor.starts.isEmpty)
        app.discardWorkout()

        app.settings.readsHeartRate = true
        app.begin(workout)
        let read = try #require(monitor.read), engine = try #require(app.engine)
        logASet(engine)
        world.advance(30)
        read(HeartReading(date: world.now, bpm: 125))
        #expect(engine.pulse?.bpm == 125)
        app.endWorkout()
        #expect(app.ending?.logged.heart.highest == 125)
        while monitor.read != nil { await Task.yield() }
        app.closeSummary()

        app.begin(workout)
        #expect(monitor.starts == [.strength, .strength] && monitor.read != nil && app.engine?.measuresHeart == true)
        app.discardWorkout()
        while monitor.read != nil { await Task.yield() }
    }

    @Test func aRunningWorkoutIsMeasuredAgainAfterARelaunch() {
        let monitor = Monitor(), defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        _ = world.start(world.workout(["incline-db-press"]))
        defaults.set(true, forKey: "readsHeartRate")
        let app = world.app(defaults: defaults, heart: monitor)
        #expect(app.engine != nil && monitor.starts.count == 1)
    }

    @Test func anExportBringsItBack() throws {
        world.log(world.workout(["incline-db-press"]), on: "2026-12-17", [[weighted(60, 10)]])
        #expect(!String(decoding: try world.library.export().data(), as: UTF8.self).contains("heartRate"))
        let engine = world.start(world.workout(["incline-db-press"]))
        logASet(engine)
        for i in 0..<20 { beat(engine, 100 + i, after: Double(i * 5)) }
        let logged = try #require(engine.end()).logged
        var file = try ExportFile(json: world.library.export().data())
        let other = World(world.now)
        other.library.add(file)
        #expect(other.library.history[logged.id]?.heart == logged.heart && logged.heart.highest == 119)

        // A file can say anything.
        let i = try #require(file.sessions.firstIndex { $0.id == logged.id }), third = World(world.now)
        file.sessions[i].heartRate = .init(everySeconds: 5, bpm: [.max, -3, 120] + Array(repeating: 99, count: 100_000))
        third.library.add(file)
        let heart = try #require(third.library.history[logged.id]?.heart)
        #expect(heart.bpm.prefix(3) == [0, 0, 120] && heart.bpm.count == 12 * 720)
        file.sessions[i].heartRate = .init(everySeconds: 1, bpm: [120])
        let fourth = World(world.now)
        fourth.library.add(file)
        #expect(fourth.library.history[logged.id]?.heart.isEmpty == true)
    }

    /// What comes from Apple Health goes to the provider only behind a switch of its own, and this has none.
    @Test func theCoachIsNotTold() throws {
        let engine = world.start(world.workout(["incline-db-press"]))
        logASet(engine)
        beat(engine, 187, after: 5)
        _ = try #require(engine.end())
        let library = world.library!
        let text = CoachSummary.text(history: library.history, catalog: catalog, log: library.dayLog, plans: [:], units: lb)
        #expect(!text.contains("187") && !text.localizedCaseInsensitiveContains("heart"))
    }
}
