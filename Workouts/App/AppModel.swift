// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Observation
import SwiftData

enum AppTab: CaseIterable { case today, workouts, progress, coach }

@MainActor @Observable
final class AppModel {
    let container: ModelContainer
    let library: Library
    let settings: Settings
    let media: ExerciseMedia
    let coach: Coach
    let now: () -> Date
    /// The Live Activity and the notification. Nil in tests and demos.
    @ObservationIgnored private let presence: WorkoutPresence?
    @ObservationIgnored let health: HealthWriter?
    @ObservationIgnored private let heart: (any HeartSource)?
    /// What is being written to Apple Health. One after the other, so a workout is there before it is corrected or deleted.
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private let weighIns: () async -> [BodyMass]
    @ObservationIgnored private let recentMeals: () async -> Nutrition
    @ObservationIgnored private let notifications: NotificationAccess

    var tab = AppTab.today
    /// The keyboard is up on a tab, so the tab bar makes room for it.
    var isTyping = false
    /// The day picked on Today. Nil follows today.
    var selectedDay: DayKey?
    /// Kept as a value so the screens change when the day does.
    private(set) var today: DayKey
    /// The running workout. While there is one, it covers the app.
    private(set) var engine: SessionEngine?
    /// The workout that just ended, until its summary is closed.
    private(set) var ending: SessionEngine.Ending?
    /// Empty when it is turned off or Apple Health has nothing from the last days.
    private(set) var nutrition = Nutrition()
    /// iOS was told not to show notifications from this app.
    private(set) var notificationsAreDenied = false
    /// "Saved to Apple Health · Strength Training", once it is true.
    var healthNote: String?
    /// The summary's switch. The changes are already in the workout, so off puts the old list back.
    var keepsChanges = true {
        didSet {
            guard let ending, let before = ending.listBefore, let workout = library.workout(ending.logged.workoutID), keepsChanges != oldValue else { return }
            library.saveWorkout(workout, name: workout.name, exercises: keepsChanges ? ending.listAfter : before)
        }
    }

    var catalog: Catalog { library.catalog }

    init(container: ModelContainer, catalog: Catalog, media: ExerciseMedia = .bundled(), defaults: UserDefaults,
         presence: WorkoutPresence? = nil, health: HealthWriter? = nil, heart: (any HeartSource)? = nil, coach: any CoachService = ProviderService(),
         keys: KeyStore, coachSetup: UserDefaults? = nil, bodyMass: (() async -> BodyMass?)? = nil,
         weighIns: (() async -> [BodyMass])? = nil, meals: ((DayKey, DayKey) async -> [NutritionDay])? = nil,
         notifications: NotificationAccess = .system, folder: URL, now: @escaping () -> Date = { Date() }) {
        self.container = container
        self.media = media
        self.now = now
        self.presence = presence
        self.health = health
        self.heart = heart
        self.notifications = notifications
        self.weighIns = weighIns ?? { await health?.bodyMasses() ?? [] }
        let meals = meals ?? { await health?.nutrition(from: $0, to: $1) ?? [] }
        let recentMeals = { () async -> Nutrition in
            let day = DayKey(now())
            return Nutrition(await meals(day.adding(1 - Nutrition.span), day), today: day)
        }
        self.recentMeals = recentMeals
        let today = DayKey(now())
        self.today = today
        settings = Settings(defaults: defaults, today: today, folder: folder)
        library = Library(context: container.mainContext, catalog: catalog, firstUse: settings.firstUse, now: now)
        self.coach = Coach(service: coach, keys: keys, setup: coachSetup, defaults: defaults, library: library, settings: settings,
                           bodyMass: bodyMass ?? { await health?.bodyMass() }, meals: recentMeals)
        self.coach.start = { [weak self] plan in
            guard let self, engine == nil, ending == nil else { return false }
            start(plan)
            return engine != nil
        }
        self.coach.correct = { [weak self] in self?.correct(session: $0.session, exercise: $0.exercise, row: $0.row, $0.numbers) }
        self.coach.erase = { [weak self] in self?.delete(session: $0.session) }
        if let session = library.active { engine = SessionEngine(session: session, library: library, units: settings.units) }
        if let engine { follow(engine) } else { presence?.clear() }
    }

    private func follow(_ engine: SessionEngine) {
        engine.onChange = { [weak self, weak engine] in
            guard let self, let engine, self.engine === engine else { return }
            presence?.show(engine)
        }
        presence?.show(engine)
        guard settings.readsHeartRate, let heart else { return }
        engine.measuresHeart = true
        let activity = HealthPlan.activity(for: engine.exercises.compactMap { catalog[$0.exerciseID] })
        heart.start(activity, at: engine.session.startedAt) { [weak engine] in engine?.add($0) }
    }

    /// The one that is open, for shortcuts.
    private(set) static weak var current: AppModel?

    /// Lets shortcuts and the buttons of widgets and the Live Activity reach this model.
    func answerButtons() {
        Self.current = self
        WorkoutActions.start = { [weak self] id in
            guard let self, let plan = library.openPlans(on: today).first(where: { $0.id == id }) else { return }
            begin(plan)
        }
        WorkoutActions.log = { [weak self] row in
            guard let engine = self?.engine, let exercise = engine.exercises.first(where: { $0.rows.contains { $0.id == row } }) else { return }
            engine.logPlaceholder(row: row, of: exercise)
        }
        WorkoutActions.skipRest = { [weak self] in self?.engine?.clearRest() }
    }

    /// From a widget or a notification.
    func showToday() {
        selectedDay = nil
        tab = .today
    }

    /// Adds a log from a file.
    func add(_ file: ExportFile) {
        library.add(file)
        settings.firstUse = library.firstUse
    }

    /// Call when the app comes forward and when the calendar day changes.
    func refreshDay() {
        let day = DayKey(now())
        guard day != today else { return }
        if selectedDay == today { selectedDay = nil }
        today = day
    }

    // MARK: The running workout

    func start(_ plan: PlanItem) {
        guard let workout = library.workout(plan.workoutID) else { return }
        engine = SessionEngine.start(workout, plan: plan, library: library, units: settings.units)
        if let engine { follow(engine) }
    }

    /// Starts it from outside the app, where another one may be running or its summary still open.
    func begin(_ plan: PlanItem) {
        guard engine == nil, DayRules.canStart(plan.day, today: today), !plan.isRest else { return }
        if ending != nil { closeSummary() }
        start(plan)
    }

    /// The same for a workout. One that is not planned is put on today first.
    func begin(_ workout: Workout) {
        guard engine == nil, let plan = library.openPlans(on: today).first(where: { $0.workoutID == workout.id }) ?? library.plan(workout, on: today) else { return }
        begin(plan)
    }

    func endWorkout() {
        keepsChanges = true
        healthNote = nil
        let ended = engine?.end()
        engine = nil
        ending = ended
        presence?.clear()
        refreshDay()
        saveToHealth(ended?.logged)
    }

    func closeSummary() {
        ending = nil
        healthNote = nil
        selectedDay = nil
        tab = .today
    }

    func discardWorkout() {
        saveToHealth(nil)
        engine?.discard()
        engine = nil
        presence?.clear()
        refreshDay()
    }

    /// Off takes its tab away and stops it at once. Keys and chats stay for when it is turned on again.
    func setCoach(_ isOn: Bool) {
        settings.coachIsOn = isOn
        guard !isOn else { return }
        coach.stop()
        if tab == .coach { tab = .today }
    }

    // MARK: Reminders

    /// What the phone is going to say, from what is known now.
    var reminders: [Reminder] {
        guard !notificationsAreDenied else { return [] }
        var log = library.dayLog
        log.today = today
        let plans = library.plans.keys.filter { $0 >= today }.reduce(into: [DayKey: Reminder.Plan]()) { plans, day in
            let open = library.openPlans(on: day).filter { !$0.isRest }
            guard !open.isEmpty else { return }
            let lengths = open.compactMap { $0.workoutID.flatMap(library.history.last(workoutID:))?.duration }
            plans[day] = .init(names: open.map(\.name), duration: lengths.count == open.count ? lengths.reduce(0, +) : nil)
        }
        return Reminder.upcoming(log, plans: plans, workout: settings.workoutReminder, streak: settings.streakReminder, now: now())
    }

    /// Turning one on is when iOS asks for permission. It stays off without it.
    func setReminder(_ reminder: ReferenceWritableKeyPath<Settings, ReminderSetting>, _ isOn: Bool) async {
        if isOn {
            notificationsAreDenied = await !notifications.request()
            guard !notificationsAreDenied else { return }
        }
        settings[keyPath: reminder].isOn = isOn
    }

    /// Call when the app comes forward: it may have been changed in the Settings app.
    func syncNotifications() async { notificationsAreDenied = await notifications.isDenied() }

    // MARK: Apple Health

    /// Turning it on is when iOS asks for permission. It stays off without it. Returns what to tell the user.
    func setHealth(_ isOn: Bool) async -> String? {
        guard isOn else {
            settings.healthIsOn = false
            return nil
        }
        guard let health, HealthWriter.isAvailable else { return String(localized: "Apple Health isn't available on this device.") }
        do {
            settings.healthIsOn = try await health.requestAccess()
            // The same sheet asked for it. It stays off for someone who turned it off.
            if settings.showsNutrition == nil { settings.showsNutrition = true }
            await syncNutrition()
        } catch { return String(localized: "Couldn't connect to Apple Health.") }
        return settings.healthIsOn ? nil : Self.accessNeeded
    }

    private static var accessNeeded: String {
        String(localized: "Allow Workouts access in the Health app under Profile > Apps, then try turning this on again.")
    }

    /// Turning it on is when iOS asks for permission. It stays off without it. Returns what to tell the user.
    func setReadsHeartRate(_ isOn: Bool) async -> String? {
        if isOn {
            guard let health, HealthWriter.isAvailable else { return String(localized: "Apple Health isn't available on this device.") }
            do { guard try await health.requestHeartRate() else { return Self.accessNeeded } } catch { return String(localized: "Couldn't connect to Apple Health.") }
        }
        settings.readsHeartRate = isOn
        return nil
    }

    /// Turning it on is when iOS asks for permission to read it. Returns what to tell the user.
    func setReadsBodyWeight(_ isOn: Bool) async -> String? {
        if isOn {
            guard let health, HealthWriter.isAvailable else { return String(localized: "Apple Health isn't available on this device.") }
            do { try await health.requestBodyMass() } catch { return String(localized: "Couldn't connect to Apple Health.") }
        }
        settings.readsBodyWeight = isOn
        await syncBodyWeight()
        return nil
    }

    /// Turning it on is when iOS asks for permission to read it. Returns what to tell the user.
    func setShowsNutrition(_ isOn: Bool) async -> String? {
        if isOn {
            guard let health, HealthWriter.isAvailable else { return String(localized: "Apple Health isn't available on this device.") }
            do { try await health.requestNutrition() } catch { return String(localized: "Couldn't connect to Apple Health.") }
        }
        settings.showsNutrition = isOn
        await syncNutrition()
        return nil
    }

    /// Call when the app comes forward: a weight or a meal may have come in.
    func syncHealth() async {
        await syncBodyWeight()
        await syncNutrition()
    }

    func syncBodyWeight() async {
        library.bodyWeights = settings.readsBodyWeight ? BodyWeights(await weighIns()) : BodyWeights()
    }

    func syncNutrition() async {
        guard settings.showsNutrition == true else { return nutrition = Nutrition() }
        let found = await recentMeals()
        // It may have been turned off while Health was looking.
        nutrition = settings.showsNutrition == true ? found : Nutrition()
    }

    /// Turning it on is when iOS asks for permission to read it.
    func setSendsBodyWeight(_ isOn: Bool) async {
        if isOn { try? await health?.requestBodyMass() }
        settings.sendsBodyWeight = isOn
    }

    /// The same for the calories and macros.
    func setSendsNutrition(_ isOn: Bool) async {
        if isOn { try? await health?.requestNutrition() }
        settings.sendsNutrition = isOn
    }

    /// Also ends the measuring. Nil when nothing was logged, which leaves no workout in Apple Health either.
    private func saveToHealth(_ session: LoggedSession?) {
        write { [self] in
            let live = await heart?.end()
            guard let session, settings.healthIsOn, let health else {
                live?.discardWorkout()
                return
            }
            do {
                let activity = try await health.save(session, catalog: catalog, live: live)
                healthNote = String(localized: "Saved to Apple Health · \(activity.name)")
            } catch {
                healthNote = String(localized: "Couldn't save this workout to Apple Health")
            }
        }
    }

    private func write(_ next: @escaping () async -> Void) {
        let before = writing
        writing = Task {
            await before?.value
            await next()
        }
    }

    /// Corrects one number in a past set. A new distance is written to Apple Health too.
    func correct(session: UUID, exercise: UUID, row: UUID, _ numbers: [SetField: Double]) {
        guard library.correct(session: session, exercise: exercise, row: row, numbers), numbers[.distance] != nil,
              settings.healthIsOn, let health, let corrected = library.history[session] else { return }
        write { [catalog] in try? await health.replace(corrected, catalog: catalog) }
    }

    /// Deletes a workout from the log, and from Apple Health if it was saved there.
    func delete(session: UUID) {
        guard library.delete(session: session), let health else { return }
        write { try? await health.delete(session) }
    }
}
