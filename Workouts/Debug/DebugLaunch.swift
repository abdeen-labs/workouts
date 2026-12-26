// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

#if DEBUG
import Foundation
import SwiftData
import SwiftUI

/// `-demo <name>` opens the app on the artboards' sample data, in memory, so a screen can be held up against its
/// artboard. The user's own log is never touched. Only the Coach's keys and model are the user's own.
@MainActor
enum DebugLaunch {
    static func model() throws -> AppModel? {
        guard let demo = UserDefaults.standard.string(forKey: "demo") else { return nil }
        let suite = "demo"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let defaults = UserDefaults(suiteName: suite)!
        let today = DayKey(Date())
        defaults.set(today.adding(-420).description, forKey: "firstUse")
        defaults.set(try JSONEncoder().encode(UnitPreference(weight: .lb, distance: .mi)), forKey: "units")

        let container = try Store.container(inMemory: true), catalog = try Catalog.bundled()
        if demo != "empty" { Seed(context: container.mainContext, catalog: catalog, today: today).fill() }
        // `-coach off` is turned off. Otherwise the Coach is the real one, with the user's own key and model. `-chats 5` adds that many chats.
        if UserDefaults.standard.string(forKey: "coach") == "off" { defaults.set(false, forKey: "coachIsOn") }
        Seed.chats(UserDefaults.standard.integer(forKey: "chats")).forEach(container.mainContext.insert)
        // `-weight 78.2` stands in for the one in Apple Health.
        let weight = UserDefaults.standard.string(forKey: "weight").flatMap(Double.init)
        if let name = UserDefaults.standard.string(forKey: "name") { defaults.set(name, forKey: "name") }
        if weight != nil { defaults.set(true, forKey: "readsBodyWeight") }
        // `-nutrition 7` stands in for that many days of meals in Apple Health. Without it, the switch reads the real ones.
        let days = UserDefaults.standard.integer(forKey: "nutrition")
        if days > 0 { defaults.set(true, forKey: "showsNutrition") }
        let clock = Clock()
        // `-art none` shows the app as a Release build does: without the preview art, with the free stills.
        let media = ExerciseMedia.bundled(hasPreview: UserDefaults.standard.string(forKey: "art") != "none")
        let app = AppModel(container: container, catalog: catalog, media: media, defaults: defaults,
                           presence: UserDefaults.standard.string(forKey: "presence") == nil ? nil : WorkoutPresence(),
                           health: HealthWriter(), keys: .app, coachSetup: .standard,
                           bodyMass: { weight.map { BodyMass(kg: $0, day: today.adding(-3)) } },
                           weighIns: { weight.map { [BodyMass(kg: $0, day: today.adding(-3))] } ?? [] },
                           meals: days > 0 ? { _, today in (0..<days).map(Seed.meals(today)) } : nil,
                           folder: .temporaryDirectory.appending(path: "demo"), now: { clock.now })
        // "+1" or "~2": a leading minus would read as another argument.
        if let days = UserDefaults.standard.string(forKey: "day").flatMap({ Int($0.replacingOccurrences(of: "~", with: "-")) }) { app.selectedDay = today.adding(days) }
        for name in UserDefaults.standard.string(forKey: "also")?.split(separator: ",") ?? [] {
            app.library.plan(app.library.workouts.first { $0.name == name }, on: app.selectedDay ?? today)
        }
        if let live = UserDefaults.standard.string(forKey: "live") {
            Live(app: app, clock: clock).play(live)
            // Held still for pictures unless asked to run.
            if UserDefaults.standard.string(forKey: "ticking") != nil {
                clock.release()
                Live(app: app, clock: clock).keepBeating()
            }
        }
        if let name = UserDefaults.standard.string(forKey: "tab") {
            app.tab = AppTab.allCases.first { "\($0)" == name } ?? .today
        }
        return app
    }

    /// The app's clock, which a demo can set.
    @MainActor final class Clock {
        private var fixed: Date?
        private var ahead: TimeInterval = 0
        var now: Date { fixed ?? Date() + ahead }
        func set(_ date: Date) { fixed = date }
        func advance(_ seconds: TimeInterval) { fixed = now + seconds }
        func release() {
            ahead = now.timeIntervalSinceNow
            fixed = nil
        }
    }

    /// Plays a workout up to the moment an artboard shows, through the same calls the screens make.
    @MainActor struct Live {
        let app: AppModel
        let clock: Clock

        /// `-heart 120` stands in for a monitor, with a heart that beats about that fast.
        private func beat(_ engine: SessionEngine) {
            let bpm = UserDefaults.standard.integer(forKey: "heart"), start = engine.session.startedAt
            guard bpm > 0 else { return }
            engine.measuresHeart = true
            for second in stride(from: 0, to: Int(clock.now.timeIntervalSince(start)) + 1, by: HeartRate.step) {
                engine.add(HeartReading(date: start + Double(second), bpm: Seed.pulse(bpm, second)))
            }
        }

        /// A new reading every few seconds, as from AirPods.
        func keepBeating() {
            let bpm = UserDefaults.standard.integer(forKey: "heart")
            guard bpm > 0 else { return }
            Task { [weak app] in
                while let engine = app?.engine {
                    let now = clock.now
                    engine.add(HeartReading(date: now, bpm: Seed.pulse(bpm, Int(now.timeIntervalSince(engine.session.startedAt)) * 3)))
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }

        func play(_ name: String) {
            defer { if let engine = app.engine { beat(engine) } }
            // Noon for pictures. In real time when it has to agree with the Lock Screen, which has its own clock.
            let isReal = UserDefaults.standard.string(forKey: "presence") != nil
            let start = isReal ? Date() - 1122 : Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
            clock.set(start)
            let isLower = name == "warmup" || name == "superset"
            let lower = isLower ? app.library.workouts.first { $0.name == "Lower Body" } : nil
            if let lower { app.library.plan(lower, on: app.today) }
            guard let plan = app.library.openPlans(on: app.today).first(where: { lower == nil || $0.workoutID == lower?.id }) else { return }
            app.start(plan)
            guard let engine = app.engine else { return }
            func at(_ minutes: Int, _ seconds: Int) { clock.set(start + Double(minutes * 60 + seconds)) }
            func log(_ exercise: Int, _ rows: [(weight: Double, reps: Double)]) {
                for (i, row) in rows.enumerated() {
                    let item = engine.exercises[exercise]
                    clock.advance(60)
                    engine.enter(.weight, row.weight, row: item.rows[i].id, of: item)
                    engine.enter(.reps, row.reps, row: item.rows[i].id, of: item)
                }
            }
            func segment(_ i: Int, _ values: [Double]) {
                let item = engine.exercises[0]
                for (field, value) in zip(engine.info(item)!.fields, values) { engine.enter(field, value, row: item.rows[i].id, of: item) }
            }
            func show(_ i: Int) { engine.show(engine.exercises[i]) }

            if isLower {
                if name == "superset" { show(3) }
                let item = engine.current
                at(9, 0)
                engine.logPlaceholder(row: item.rows[0].id, of: item)
                return clock.advance(40)
            }
            if name == "cardio" {
                at(10, 0); segment(0, [600, 0.5, 6, 3])
                engine.startClock(row: engine.exercises[0].rows[1].id, of: engine.exercises[0])
                return at(14, 12)
            }
            segment(0, [600, 0.5, 6, 3]); segment(1, [640, 0.6, 10, 3.4])
            log(1, [(95, 12), (95, 12), (95, 10)])
            show(2)
            if name == "idle" { engine.clearRest(); return at(16, 5) }
            if name == "adjust" { engine.clearRest(); engine.adjustRest(by: 15); return at(16, 5) }
            at(17, 54); log(2, [(60, 10)]); at(17, 54)
            let item = engine.exercises[2]
            engine.enter(.reps, nil, row: item.rows[0].id, of: item)
            engine.enter(.reps, 10, row: item.rows[0].id, of: item)
            at(18, 42)
            switch name {
            case "weighted", "list", "end", "form": return
            case "paused": return engine.pauseRest()
            case "over": return at(17, 54 + 120 + 14)
            case "changes":
                engine.add([app.catalog["dumbbell-farmers-walk"]!])
                engine.move(from: 4, to: 3)
            case "carry":
                engine.add([app.catalog["dumbbell-farmers-walk"]!])
                show(6)
                let walk = engine.exercises[6]
                engine.enter(.weight, 70, row: walk.rows[0].id, of: walk)
                engine.enter(.distance, 100, row: walk.rows[0].id, of: walk)
                return clock.advance(48)
            default: break
            }
            log(2, [(60, 10), (60, 9), (55, 8)])
            at(26, 17)
            show(3)
            log(3, [(35, 10), (35, 10)]); at(26, 17)
            if name == "side" { engine.startRest(); return at(27, 5) }
            log(3, [(35, 10), (35, 10), (35, 8)])
            show(4)
            at(32, 32); log(4, [(0, 9)]); at(32, 32)
            if name == "bodyweight" { engine.startRest(); return at(33, 20) }
            log(4, [(0, 9), (0, 7), (0, 6)])
            show(5)
            let plank = engine.exercises[5]
            engine.enter(.time, 60, row: plank.rows[0].id, of: plank)
            at(38, 15); engine.startClock(row: plank.rows[1].id, of: plank)
            at(38, 47)
            if name == "hold" { return }
            at(39, 5); engine.stopClock(row: plank.rows[1].id, of: plank)
            engine.enter(.time, 45, row: plank.rows[2].id, of: plank)
            at(52, 18)
            beat(engine)
            app.endWorkout()
            if name == "done" { app.closeSummary() }
            if name == "summary" { app.healthNote = String(localized: "Saved to Apple Health · \(HealthPlan.Activity.strength.name)") }
        }
    }
}

/// `-page units|exercises|import|reminders|health|coach|provider|key|model|sources|samples` with `-show settings` opens that page. `-open chat` opens the newest chat
/// in the Coach tab, `-open chats` the list of them too.
@MainActor
enum DebugPages {
    /// `-exercise` with an exercise's ID, a page, or one trophy: `squat:weight`, `chest:volume`, `training:streak`.
    static func page(_ id: String) -> ProgressPage {
        let pages: [String: ProgressPage] = ["muscles": .muscles, "past": .workouts, "nutrition": .nutrition, "trophies": .trophies, "lifts": .lifts, "regions": .regions,
                                             "equipment": .equipment]
        let parts = id.split(separator: ":").map(String.init)
        guard parts.count == 2, let goal = Goal.allCases.first(where: { "\($0)" == parts[1] }) else { return pages[id] ?? .exercise(id) }
        let subject = BodyRegion(rawValue: parts[0]).map(Track.Subject.region) ?? EquipmentGroup(rawValue: parts[0]).map(Track.Subject.equipment)
            ?? Lift(rawValue: parts[0]).map(Track.Subject.lift) ?? .training
        return .trophy(Track(goal: goal, subject: subject))
    }

    static var coachPage: String? { UserDefaults.standard.string(forKey: "open") }

    static var page: [SettingsPage]? {
        switch UserDefaults.standard.string(forKey: "page") {
        case "units": [.units]
        case "body": [.body]
        case "exercises": [.exercises]
        case "import": [.importing]
        case "reminders": [.reminders]
        case "health": [.health]
        case "coach": [.coach]
        case "provider": [.coach, .provider]
        case "key": [.coach, .provider, .key(.anthropic)]
        case "model": [.coach, .model]
        case "sources": [.sources]
        case "samples": [.samples]
        default: nil
        }
    }
}

/// `-show <screen>` opens one sheet straight away.
struct DebugStage<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(AppModel.self) private var app
    @State private var isShown = false

    private var screen: String? { UserDefaults.standard.string(forKey: "show") }
    private var isCover: Bool { screen == "builder" || screen == "newbuilder" }

    var body: some View {
        content
            .onAppear { isShown = screen != nil }
            .sheet(isPresented: Binding { isShown && !isCover } set: { isShown = $0 }) { view }
            .fullScreenCover(isPresented: Binding { isShown && isCover } set: { isShown = $0 }) { view }
    }

    @ViewBuilder private var view: some View {
        let day = app.selectedDay ?? app.today
        switch screen {
        case "list": if let engine = app.engine { ExerciseListSheet(engine: engine) }
        case "end": if let engine = app.engine { EndSheet(engine: engine) }
        case "swap": if let engine = app.engine { SwapSheet(exercise: engine.current, engine: engine) }
        case "form": if let engine = app.engine, let exercise = engine.info(engine.current) { FormSheet(exercise: exercise) }
        case "workout": if let workout = app.library.workouts.first(where: { $0.name == "Lower Body" }) { WorkoutPage(task: WorkoutTask(workout, day: day)) }
        case "builder": BuilderView(workout: app.library.workouts.first) { _ in }
        case "newbuilder": BuilderView(workout: nil) { _ in }
        case "picker": PickerSheet { _, _ in }
        case "exercise": ExerciseEditor(EditorTask.new().exercise, isNew: true) { _ in }
        case "import": ImportSheet { _ in }
        case "muscle": FilterSheet(title: "Muscle", options: MuscleGroup.allCases.map { ($0, $0.name) }, selection: .constant(.chest))
        case "equipment": FilterSheet(title: "Equipment", options: app.catalog.equipment.map { ($0, Equipment.name($0)) }, selection: .constant(nil))
        case "settings": SettingsSheet()
        case "correct":
            if let last = app.library.history.entries(for: UserDefaults.standard.string(forKey: "exercise") ?? "incline-db-press").last {
                CorrectionSheet(session: last.session.id, exercise: last.exercise.id)
            }
        case "session": if let session = app.library.history.sessions(on: day).first { SessionSheet(id: session.id) }
        default: EmptyView()
        }
    }
}

/// A year of training that ends the way the artboards show it.
@MainActor
struct Seed {
    let context: ModelContext
    let catalog: Catalog
    let today: DayKey

    static let upper = ["incline-treadmill-walk", "kneeling-cable-row", "incline-db-press", "one-arm-kettlebell-row", "pull-up", "high-plank"]
    static let lower = ExerciseList(groups: [["front-squat"], ["romanian-deadlift"], ["bulgarian-split-squat"], ["glute-bridge", "standing-calf-raise"]])
    static let walk = ["incline-treadmill-walk"]

    /// What was eaten that many days before today, which is not over yet.
    static func meals(_ today: DayKey) -> (Int) -> NutritionDay {
        { back in
            let share = back == 0 ? 0.45 : 1 + Double((back * 37) % 11 - 5) / 50
            return NutritionDay(day: today.adding(-back), kcal: 2480 * share, protein: 164 * share, carbs: 268 * share, fat: 79 * share)
        }
    }

    /// Slow at first, then up quickly with each set and down slowly in the rest after it.
    static func pulse(_ bpm: Int, _ second: Int) -> Int {
        let time = Double(second), warm = min(1, time / 480), turn = time.truncatingRemainder(dividingBy: 215)
        let effort = turn < 50 ? turn / 50 : exp(-(turn - 50) / 70)
        return bpm - 36 + Int(warm * (22 + 34 * effort) + 7 * sin(time / 640) + 2 * sin(time / 11))
    }

    func fill() {
        let created = today.adding(-400).date()
        let upper = Workout(name: "Upper Body", exercises: ExerciseList(Self.upper), createdAt: created)
        let lower = Workout(name: "Lower Body", exercises: Self.lower.filter { catalog[$0] != nil }, createdAt: created + 1)
        let walk = Workout(name: "Incline Walk", exercises: ExerciseList(Self.walk), createdAt: created + 2)
        [upper, lower, walk].forEach(context.insert)

        // Newest first: what was done on each day before today, until there are 148 workouts.
        var days: [(day: DayKey, workout: Workout)] = []
        var back = 1
        while days.count < 148 {
            let day = today.adding(-back)
            let inBestRun = (120...150).contains(back)
            switch back % 7 {
            // The day that ends the best run at 31.
            case 4 where back == 151: break
            case 1, 4: days.append((day, lower))
            case 2, 5: days.append((day, upper))
            case 0 where back == 14: days.append((day, walk))
            case 3: rest(day)
            // Sundays: a rest day in the current run and in the best one, a miss otherwise.
            case 6 where back < 13 || inBestRun: rest(day)
            case 0 where inBestRun || back < 13: rest(day)
            default: break
            }
            back += 1
        }
        let total = days.count
        for (recent, entry) in days.enumerated() { log(entry.workout, on: entry.day, recent: recent, progress: 1 - Double(recent) / Double(total)) }
        context.insert(PlanItem(day: today, workout: upper, createdAt: Calendar.current.startOfDay(for: today.date())))
        try? context.save()
    }

    /// Saved chats, newest first.
    static func chats(_ count: Int) -> [Chat] {
        let talks: [(String, [(String, String)])] = [
            ("Is my incline press stalling?", [
                ("Is my incline press stalling?", "Not yet. You went from 9 × 60 to 10 × 60 this month, which is slow but still up. Your second set is where it fades: 8 reps, the same as three weeks ago."),
                ("What should I change?", "Rest a full three minutes before the second set for the next two sessions. If it still stops at 8, take 55 for the last set and aim for 12."),
            ]),
            ("Why did leg volume drop?", [("Why did leg volume drop?", "Friday's Lower Body ended after two exercises. The other sessions match the week before.")]),
            ("Calf raises: how often?", [("How often should I train calves?", "You haven't trained them in two weeks. Adding two short sessions a week after squats would get them back on track.")]),
            ("Rows or pull-ups first?", [("Should I do rows or pull-ups first?", "Pull-ups, since your performance on them drops fastest when you're tired.")]),
            ("A four day split", [("Can you fit my training into four days?", "Yes. Upper, lower, rest, upper, lower covers everything you do now.")]),
        ]
        return talks.prefix(count).enumerated().map { index, talk in
            let chat = Chat(title: talk.0, createdAt: Date() - [0, 26, 75, 100, 820][index] * 3600)
            chat.exchanges = talk.1.map { Exchange(question: $0.0, answer: $0.1, model: "Sample") }
            return chat
        }
    }

    /// Someone who started six days ago.
    func fillWeek() {
        let created = today.adding(-6).date()
        let upper = Workout(name: "Upper Body", exercises: ExerciseList(Self.upper), createdAt: created)
        let lower = Workout(name: "Lower Body", exercises: Self.lower.filter { catalog[$0] != nil }, createdAt: created + 1)
        [upper, lower].forEach(context.insert)
        log(upper, on: today.adding(-6), recent: 40, progress: 0.1)
        rest(today.adding(-5))
        log(lower, on: today.adding(-4), recent: 40, progress: 0.1)
        rest(today.adding(-3))
        log(upper, on: today.adding(-2), recent: 40, progress: 0.4)
        rest(today.adding(-1))
        context.insert(PlanItem(day: today, workout: lower, createdAt: Calendar.current.startOfDay(for: today.date())))
    }

    private func rest(_ day: DayKey) { context.insert(PlanItem(day: day, workout: nil, createdAt: day.date())) }

    private func log(_ workout: Workout, on day: DayKey, recent: Int, progress: Double) {
        let minutes: Double = switch workout.name { case "Upper Body": 52; case "Lower Body": recent < 2 ? 43 : 45; default: 25 }
        let start = Calendar.current.date(bySettingHour: 18, minute: 5, second: 0, of: day.date())!
        let plan = PlanItem(day: day, workout: workout, createdAt: start)
        context.insert(plan)
        let session = Session(workoutID: workout.id, planItemID: plan.id, name: workout.name, exercises: workout.exercises,
                              startedAt: start, day: day)
        session.endedAt = start + minutes * 60
        let bpm = UserDefaults.standard.integer(forKey: "heart")
        if bpm > 0 {
            var heart = HeartRate()
            for second in stride(from: 0, to: Int(minutes) * 60, by: HeartRate.step) { heart.add(Self.pulse(bpm, second + recent * 40), at: Double(second)) }
            session.heart = heart
        }
        context.insert(session)
        // Yesterday was cut short and calves have been left out for two weeks: the Coach's other two insights.
        let skipped: Set<String> = recent == 0 ? ["romanian-deadlift", "glute-bridge", "standing-calf-raise"] : recent < 9 ? ["standing-calf-raise"] : []
        var order = 0
        for group in workout.exercises.filter({ !skipped.contains($0) }).groups {
            let superset = group.count > 1 ? UUID() : nil
            for exercise in group.compactMap({ catalog[$0] }) {
                let sets = sets(exercise.id, recent: recent, progress: progress)
                // Squats are warmed up for with half the weight.
                var warmUps: [SetValues] = []
                // Squats are warmed up for with half the weight.
                if exercise.id == "front-squat", var first = sets.first {
                    first.weight = first.weight.map { ($0 / 10).rounded(.down) * 5 }
                    warmUps.append(first)
                }
                let rows: [SetRow] = (warmUps + sets).enumerated().map { i, values in
                    let minutes = order * 8 + i * 2 + 2
                    return SetRow(sourceIndex: i, isWarmUp: i < warmUps.count, values: values, enteredAt: start + Double(minutes * 60))
                }
                let item = SessionExercise(exercise: exercise, order: order, superset: superset, rows: rows)
                context.insert(item)
                item.session = session
                order += 1
            }
        }
    }

    private func sets(_ id: String, recent: Int, progress: Double) -> [SetValues] {
        func lifts(_ from: Double, _ to: Double, _ reps: [Int]) -> [SetValues] {
            let weight = ((from + (to - from) * progress) / 5).rounded(.down) * 5
            return reps.map { SetValues(weight: weight, weightUnit: .lb, reps: $0) }
        }
        func segment(_ seconds: Int, _ miles: Double, _ incline: Double, _ speed: Double) -> SetValues {
            SetValues(seconds: seconds, distance: miles, distanceUnit: .mi, incline: incline, speed: speed, speedUnit: .mi)
        }
        let dip = recent % 5 == 3 ? 1 : 0
        switch id {
        case "incline-treadmill-walk":
            return recent < 8 ? [segment(600, 0.5, 6, 3), segment(640, 0.6, 10, 3.4)] : [segment(600, 0.45 + (progress * 5).rounded(.down) * 0.01, 5, 2.8)]
        case "incline-db-press":
            if recent == 1 { return [(60.0, 9), (60, 9), (55, 8)].map { SetValues(weight: $0.0, weightUnit: .lb, reps: $0.1) } }
            if recent < 6 { return [(60.0, 9), (55, 9), (55, 8)].map { SetValues(weight: $0.0, weightUnit: .lb, reps: $0.1) } }
            return lifts(40, 59, [9 - dip, 8, 8])
        case "kneeling-cable-row": return lifts(60, 95, [12, 12 - dip, 10])
        case "one-arm-kettlebell-row": return lifts(25, 35.1, [10, 10, 8 - dip])
        // `-added 45` puts that many pounds on the first pull-ups of the last two months.
        case "pull-up" where recent < 32 && UserDefaults.standard.double(forKey: "added") > 0:
            let weight = max(5, UserDefaults.standard.double(forKey: "added") - Double(recent / 8) * 10)
            return [SetValues(weight: weight, weightUnit: .lb, reps: 5), SetValues(reps: 8), SetValues(reps: 7)]
        // One more each time lately: the Coach's first insight.
        case "pull-up": return [8, 7, 6].map { SetValues(reps: max(1, $0 - min(3, recent / 2) - Int((1 - progress) * 2))) }
        case "high-plank": return [55, 50, 45].map { SetValues(seconds: $0 - Int((1 - progress) * 5) * 5 + (recent == 6 ? 5 : 0)) }
        case "front-squat": return lifts(95, 160, [8, 8, 6 - dip])
        case "romanian-deadlift": return lifts(115, 185, [10, 10, 8])
        case "bulgarian-split-squat": return lifts(20, 35, [10, 10])
        case "glute-bridge": return [15, 15].map { SetValues(reps: $0) }
        default: return lifts(120, 200, [12, 12, 12 - dip])
        }
    }
}
#endif
