// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

/// Logs from Strong, from Hevy and from the app's own export.
@MainActor @Suite struct LogImportTests {
    let world = World(at("2026-12-19", 18))

    private let strong = """
        Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE
        2025-03-01 09:30:00,"Push, heavy",1h 5m,"Bench Press (Barbell)",W,45,10,0,0,"","",
        2025-03-01 09:30:00,"Push, heavy",1h 5m,"Bench Press (Barbell)",1,135,8,0,0,"felt ""easy""
        and light","",8
        2025-03-01 09:30:00,"Push, heavy",1h 5m,"Bench Press (Barbell)",Rest Timer,,,,120,"","",
        2025-03-01 09:30:00,"Push, heavy",1h 5m,"Pull Up",1,0,9,0,0,"","",
        2025-03-01 09:30:00,"Push, heavy",1h 5m,"Pull Up (Assisted)",1,40,12,0,0,"","",
        2025-03-01 09:30:00,"Push, heavy",1h 5m,"Running",1,0,0,3.1,1500,"","",
        2025-03-01 09:30:00,"Push, heavy",1h 5m,"Wall Balls Extreme (Machine)",1,20,15,0,0,"","",
        2025-03-08 09:30:00,"Push, heavy",50m,"Bench Press (Barbell)",1,140,8,0,0,"","",
        """

    private let hevy = """
        "title","start_time","end_time","description","exercise_title","superset_id","exercise_notes","set_index","set_type","weight_kg","reps","distance_km","duration_seconds","rpe"
        "Arms","30 Jun 2025, 19:56","30 Jun 2025, 20:58","","Bicep Curl (Dumbbell)",0,"",0,"warmup",8,15,,,
        "Arms","30 Jun 2025, 19:56","30 Jun 2025, 20:58","","Bicep Curl (Dumbbell)",0,"",1,"normal",12.5,10,,,
        "Arms","30 Jun 2025, 19:56","30 Jun 2025, 20:58","","Triceps Rope Pushdown",0,"",0,"normal",20,12,,,
        "Arms","30 Jun 2025, 19:56","30 Jun 2025, 20:58","","Plank",,"",0,"normal",,,,60,
        """

    /// Every name as its exact match, or as a new exercise.
    private func file(_ log: ForeignLog, _ weight: WeightUnit = .lb, keepsWorkouts: Bool = true) -> ExportFile {
        let matches = Dictionary(uniqueKeysWithValues: log.names.map { ($0, catalog.same(as: $0).map { ForeignLog.Match.known($0.id) } ?? .new) })
        return log.with(weight).file(matches, catalog: catalog, workouts: [], keepsWorkouts: keepsWorkouts, now: world.now)
    }

    @Test func aLogFromStrong() throws {
        let log = try ForeignLog(csv: strong)
        #expect(log.needsWeightUnit && log.sessions.count == 2 && log.names.first == "Bench Press (Barbell)")
        world.library.add(file(log))

        let first = try #require(world.library.history.sessions.first)
        #expect(first.name == "Push, heavy" && first.start == at("2025-03-01", 9, 30) && first.end == at("2025-03-01", 10, 35))
        #expect(first.exercises.map(\.exerciseID).prefix(4) == ["bench-press", "pull-up", "assisted-pull-ups", "running"])
        #expect(first.exercises[0].sets.map(\.isWarmUp) == [true, false])
        #expect(first.exercises[0].sets.map(\.values) == [weighted(45, 10), weighted(135, 8)])
        #expect(first.exercises[1].sets.map(\.values) == [SetValues(reps: 9)])
        #expect(first.exercises[2].sets.map(\.values) == [weighted(-40, 12)])
        #expect(first.exercises[3].sets.map(\.values) == [SetValues(seconds: 1500, distance: 3.1, distanceUnit: .mi)])

        let own = try #require(world.library.catalog[first.exercises[4].exerciseID])
        #expect(own.isOwn && own.name == "Wall Balls Extreme (Machine)" && own.kind == .weighted && own.equipment == "machine")
        // The workout they repeat is saved, with the exercises of its last time.
        #expect(world.library.workouts.map(\.name) == ["Push, heavy"])
        #expect(world.library.workouts[0].exerciseIDs == ["bench-press"])
        #expect(world.library.history.sessions.allSatisfy { $0.workoutID == world.library.workouts[0].id })
    }

    @Test func aLogFromHevy() throws {
        let log = try ForeignLog(csv: hevy)
        #expect(!log.needsWeightUnit)
        // Its units are its own, whatever the app is set to.
        world.library.add(file(log, .lb))
        let exercises = try #require(world.library.history.sessions.first).exercises
        #expect(exercises.map(\.exerciseID) == ["bicep-curl", "tricep-pushdown", "plank"])
        #expect(exercises[0].sets.map(\.values) == [weighted(8, 15, .kg), weighted(12.5, 10, .kg)] && exercises[0].sets[0].isWarmUp)
        #expect(exercises[0].superset != nil && exercises[0].superset == exercises[1].superset && exercises[2].superset == nil)
        #expect(exercises[2].sets.map(\.values) == [SetValues(seconds: 60)])
        // Done once, so it is not a workout they repeat.
        #expect(world.library.workouts.isEmpty)
    }

    @Test(arguments: [("2025-03-01 09:30:00", 9, 30), ("30 Jun 2025, 19:56", 19, 56), ("Jun 30, 2025, 7:56 PM", 19, 56), ("2025-06-30T19:56:00", 19, 56)])
    func dates(text: String, hour: Int, minute: Int) throws {
        let log = try ForeignLog(csv: "title,start_time,exercise_title,reps\nA,\"\(text)\",Pull Up,5")
        let parts = Calendar.current.dateComponents([.hour, .minute], from: log.sessions[0].start)
        #expect(parts.hour == hour && parts.minute == minute)
    }

    @Test(arguments: [("1h 23m", 4980.0), ("45m", 2700), ("01:23:45", 5025), ("3600", 3600), ("", 0), ("nope", 0), ("1e300", 0), ("inf", 0), ("-60", 0), ("99999999999999999999h", 0)])
    func durations(text: String, seconds: Double) { #expect(CSV.duration(text) == seconds) }

    @Test func otherShapesOfTheSameTable() throws {
        let old = "\u{FEFF}Date;Workout Name;Exercise Name;Set Order;Weight;Weight Unit;Reps;Distance;Distance Unit;Seconds\r\n"
            + "2025-03-01 09:30:00;Legs;Squat (Barbell);1;102,5;kg;5;;;\r\n"
        let log = try ForeignLog(csv: old)
        #expect(log.sessions[0].entries[0].sets[0].values == weighted(102.5, 5, .kg))
        let new = "Workout #,Date,Workout Name,Duration (sec),Exercise Name,Set Order,Weight (kg),Reps,Distance (meters),Seconds\n"
            + "1,2025-03-01 09:30:00,Legs,1800,Farmers Walk,1,40,,30,\n"
        let carry = try ForeignLog(csv: new).sessions[0]
        #expect(carry.end.timeIntervalSince(carry.start) == 1800)
        #expect(carry.entries[0].sets[0].values == SetValues(weight: 40, weightUnit: .kg, distance: 30, distanceUnit: .m))
    }

    @Test func nonsenseIsSkippedOrRefused() throws {
        #expect(throws: ForeignLog.ReadError.unknown) { try ForeignLog(csv: "name,price\nBread,3") }
        #expect(throws: ForeignLog.ReadError.unknown) { try ForeignLog(csv: "") }
        #expect(throws: ForeignLog.ReadError.empty) { try ForeignLog(csv: "Date,Exercise Name,Weight,Reps\nnever,Squat,1,2") }
        let log = try ForeignLog(csv: "Date,Exercise Name,Weight,Reps\n2025-03-01 09:30:00,Squat,1e10,five\n2025-03-01 09:30:00,Squat,60,5\n2025-03-01 09:30:00,Squat,60,-5")
        #expect(log.sessions[0].entries[0].sets.count == 1)
    }

    /// Numbers like these would crash the app wherever they are counted.
    @Test func whatNobodyCouldLogStaysOut() throws {
        world.log(world.workout(["bench-press"]), on: "2026-12-17", [[weighted(60, 10), weighted(60, 9)]])
        let good = world.library.export(), other = World(world.now)
        func add(_ change: (inout ExportFile.SessionEntry) -> Void) {
            var file = good
            change(&file.sessions[0])
            other.library.add(file)
        }
        add { $0.day = DayKey(year: 99_999_999, month: 1, day: 1) }
        add { $0.day = DayKey(year: 2026, month: 13, day: 45) }
        add { $0.exercises[0].implements = .max }
        add { $0.exercises[0].type = "nonsense" }
        add { $0.exercises[0].sets = [.init(SetRow(values: weighted(1e300, 10))), .init(SetRow(values: weighted(60, .max))), .init(SetRow(values: weighted(60, -5)))] }
        #expect(other.library.history.sessions.isEmpty)
        // One bad set does not take the others with it.
        add {
            $0.end = .distantFuture
            $0.exercises[0].sets.append(.init(SetRow(values: weighted(.infinity, 1))))
        }
        let session = try #require(other.library.history.sessions.first)
        #expect(session.setCount == 2 && session.duration == 0)
    }

    @Test func theSameFileTwiceChangesNothing() throws {
        let file = file(try ForeignLog(csv: strong))
        world.library.add(file)
        #expect(world.library.new(in: file).isEmpty)
        // Read again, everything in it has other identifiers.
        #expect(world.library.new(in: self.file(try ForeignLog(csv: strong))).isEmpty)
        world.library.add(file)
        #expect(world.library.history.sessions.count == 2 && world.library.workouts.count == 1)
    }

    @Test func anOldLogDoesNotMakeMissedDays() throws {
        let before = world.library.dayLog
        world.library.add(file(try ForeignLog(csv: strong)))
        #expect(world.library.firstUse == day("2026-01-01") && world.library.dayLog.firstDay == before.firstDay)
    }

    @Test func anExportBringsBackEverything() throws {
        let own = CustomExercise(name: "Sled Drag", kind: .carry, equipment: nil, primary: [.quads])
        world.library.saveExercise(own)
        let list = ExerciseList(groups: [["incline-db-press", "bicep-curl"], [own.id]])
        let workout = world.library.saveWorkout(nil, name: "Mixed", exercises: list)
        let engine = world.start(workout), press = engine.exercises[0]
        engine.toggleWarmUp(row: press.rows[0].id, of: press)
        for row in press.rows.prefix(2) {
            engine.enter(.weight, 50, row: row.id, of: press)
            engine.enter(.reps, 10, row: row.id, of: press)
        }
        engine.enter(.weight, 12, row: engine.exercises[1].rows[0].id, of: engine.exercises[1])
        engine.enter(.reps, 10, row: engine.exercises[1].rows[0].id, of: engine.exercises[1])
        _ = try #require(engine.end())
        world.library.plan(workout, on: day("2026-12-21"))
        world.library.plan(nil, on: day("2026-12-22"))

        let file = try ExportFile(json: world.library.export().data())
        let other = World(world.now, firstUse: "2026-12-10")
        other.library.add(file)
        #expect(other.library.catalog[own.id]?.name == "Sled Drag")
        #expect(other.library.workouts.map(\.exercises) == [list] && other.library.workouts[0].id == workout.id)
        #expect(other.library.firstUse == day("2026-01-01"))
        #expect(other.library.openPlans(on: day("2026-12-21")).map(\.name) == ["Mixed"])
        #expect(other.library.openPlans(on: day("2026-12-22")).map(\.isRest) == [true])
        let there = try #require(other.library.history.sessions.first), here = try #require(world.library.history.sessions.first)
        #expect(there.id == here.id && there.workoutID == here.workoutID && there.setCount == here.setCount)
        #expect(there.exercises.map { $0.sets.map(\.values) } == here.exercises.map { $0.sets.map(\.values) })
        #expect(there.exercises[0].sets[0].isWarmUp && there.exercises[0].superset != nil && there.exercises[0].superset == there.exercises[1].superset)
        // And once more gives the same file.
        #expect(try other.library.export().data() == world.library.export().data())
    }
}
