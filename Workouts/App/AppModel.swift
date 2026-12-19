import Foundation
import Observation
import SwiftData

enum AppTab: CaseIterable { case today, progress, coach }

@MainActor @Observable
final class AppModel {
    let container: ModelContainer
    let library: Library
    let settings: Settings
    let media: ExerciseMedia
    let now: () -> Date
    /// The Live Activity and the notification. Nil in tests and demos.
    @ObservationIgnored private let presence: WorkoutPresence?
    @ObservationIgnored let health: HealthWriter?

    var tab = AppTab.today
    /// The day picked on Today. Nil follows today.
    var selectedDay: DayKey?
    /// Kept as a value so the screens change when the day does.
    private(set) var today: DayKey
    /// The running workout. While there is one, it covers the app.
    private(set) var engine: SessionEngine?
    /// The workout that just ended, until its summary is closed.
    private(set) var ending: SessionEngine.Ending?
    /// "Saved to Apple Health · Strength Training", once it is true.
    var healthNote: String?
    /// The summary's switch. The changes are already in the workout, so off puts the old list back.
    var keepsChanges = true {
        didSet {
            guard let ending, let before = ending.listBefore, let workout = library.workout(ending.logged.workoutID), keepsChanges != oldValue else { return }
            library.saveWorkout(workout, name: workout.name, exerciseIDs: keepsChanges ? ending.listAfter : before)
        }
    }

    var catalog: Catalog { library.catalog }

    init(container: ModelContainer, catalog: Catalog, media: ExerciseMedia = .bundled(), defaults: UserDefaults = .standard,
         presence: WorkoutPresence? = nil, health: HealthWriter? = nil, now: @escaping () -> Date = { Date() }) {
        self.container = container
        self.media = media
        self.now = now
        self.presence = presence
        self.health = health
        let today = DayKey(now())
        self.today = today
        settings = Settings(defaults: defaults, today: today)
        library = Library(context: container.mainContext, catalog: catalog, firstUse: settings.firstUse, now: now)
        if let session = library.active { engine = SessionEngine(session: session, library: library, units: settings.units) }
        if let engine { follow(engine) } else { presence?.clear() }
    }

    private func follow(_ engine: SessionEngine) {
        engine.onChange = { [weak self, weak engine] in
            guard let self, let engine, self.engine === engine else { return }
            presence?.show(engine)
        }
        presence?.show(engine)
    }

    /// Lets the Live Activity's buttons reach this model.
    func answerLiveActivity() {
        WorkoutActions.log = { [weak self] row in
            guard let engine = self?.engine, let exercise = engine.exercises.first(where: { $0.rows.contains { $0.id == row } }) else { return }
            engine.logPlaceholder(row: row, of: exercise)
        }
        WorkoutActions.skipRest = { [weak self] in self?.engine?.clearRest() }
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

    func endWorkout() {
        keepsChanges = true
        healthNote = nil
        let ended = engine?.end()
        engine = nil
        ending = ended
        presence?.clear()
        refreshDay()
        if let ended { saveToHealth(ended.logged) }
    }

    func closeSummary() {
        ending = nil
        healthNote = nil
        selectedDay = nil
        tab = .today
    }

    func discardWorkout() {
        engine?.discard()
        engine = nil
        presence?.clear()
        refreshDay()
    }

    // MARK: Apple Health

    private func saveToHealth(_ session: LoggedSession) {
        guard settings.healthIsOn, let health else { return }
        Task {
            do {
                let activity = try await health.save(session, catalog: catalog)
                healthNote = String(localized: "Saved to Apple Health · \(activity.name)")
            } catch {
                healthNote = String(localized: "Apple Health did not save this workout")
            }
        }
    }

    /// Corrects one number in a past set. A new distance is written to Apple Health too.
    func correct(session: UUID, exercise: UUID, row: UUID, field: SetField, to value: Double) {
        guard library.correct(session: session, exercise: exercise, row: row, field: field, to: value), field == .distance,
              settings.healthIsOn, let health, let corrected = library.history[session] else { return }
        Task { try? await health.replace(corrected, catalog: catalog) }
    }
}
