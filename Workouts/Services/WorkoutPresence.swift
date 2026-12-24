// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import ActivityKit
import Foundation
import UserNotifications

/// Keeps what is outside the app in step with the running workout: the Live Activity and the end-of-rest notification.
@MainActor
final class WorkoutPresence {
    /// The activity's id. `Activity` itself must not be handed between threads, so it is looked up where it is used.
    private var activity: String?
    private var shown: WorkoutAttributes.ContentState?
    private var restEnd: Date?
    /// What the notification says comes next.
    private var restText = ""
    /// Updates go out one after another, in the order they were made.
    private var queue: Task<Void, Never>?

    /// Call after every change to the workout, and once when the app opens.
    func show(_ engine: SessionEngine) {
        let state = WorkoutAttributes.ContentState(engine)
        scheduleRestOver(engine, state)
        if activity == nil { adopt(engine.session.id) }
        guard state != shown || activity == nil else { return }
        shown = state
        let content = ActivityContent(state: state, staleDate: engine.rest.endsAt)
        if let activity {
            enqueue { for match in Activity<WorkoutAttributes>.activities where match.id == activity { await match.update(content) } }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            // Fails while the app is in the background. The next change with the app in front tries again.
            activity = try? Activity.request(attributes: WorkoutAttributes(sessionID: engine.session.id, startedAt: engine.session.startedAt), content: content).id
        }
    }

    /// The workout is over, or there was none when the app opened.
    func clear() {
        activity = nil
        shown = nil
        restEnd = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.restID])
        end { _ in true }
    }

    /// After a relaunch the activity is still on the Lock Screen; take it over, and end any that belongs to another workout.
    private func adopt(_ session: UUID) {
        let mine = Activity<WorkoutAttributes>.activities.first {
            $0.attributes.sessionID == session && ($0.activityState == .active || $0.activityState == .stale)
        }?.id
        activity = mine
        end { $0 != mine }
    }

    private func end(_ isOld: (_ id: String) -> Bool) {
        // Listed now, so one that starts later is left alone.
        let ids = Set(Activity<WorkoutAttributes>.activities.map(\.id).filter(isOld))
        guard !ids.isEmpty else { return }
        enqueue { for match in Activity<WorkoutAttributes>.activities where ids.contains(match.id) { await match.end(nil, dismissalPolicy: .immediate) } }
    }

    private func enqueue(_ work: @escaping @Sendable () async -> Void) {
        let before = queue
        queue = Task {
            await before?.value
            await work()
        }
    }

    // MARK: Rest over

    private static let restID = "rest-over"

    private func scheduleRestOver(_ engine: SessionEngine, _ state: WorkoutAttributes.ContentState) {
        let end = engine.rest.endsAt.flatMap { $0 > engine.library.now() ? $0 : nil }
        let text = "\(state.exercise) · \(state.position)"
        guard end != restEnd || text != restText else { return }
        restEnd = end
        restText = text
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.restID])
        guard let end else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Rest over")
        content.body = text
        content.sound = .default
        // iOS shows it only when the app is not in front. In front, the screen and a haptic say it.
        let wait = max(1, end.timeIntervalSince(engine.library.now()))
        let request = UNNotificationRequest(identifier: Self.restID, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false))
        Task {
            // Asks the first time a rest starts, when it is clear what it is for.
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true, self.restEnd == end, self.restText == text else { return }
            try? await center.add(request)
        }
    }
}

extension WorkoutAttributes.ContentState {
    @MainActor init(_ engine: SessionEngine) {
        let exercise = engine.current, rows = exercise.rows
        let grey = engine.placeholders(for: exercise)
        self.exercise = engine.info(exercise)?.name ?? exercise.exerciseID

        let isCardio = exercise.kind == .cardio
        let open = engine.openRow(of: exercise)
        let next = open.flatMap { open in rows.firstIndex { $0.id == open.id } }
        let count = rows.count { !$0.isWarmUp }, number = next.flatMap { rows.numbers[$0] } ?? count
        position = if next.map({ rows[$0].isWarmUp }) == true { String(localized: "Warm-up") }
            else if isCardio { String(localized: "Segment \(number) of \(count)") } else { String(localized: "Set \(number) of \(count)") }
        if let next {
            lastTime = engine.lastValues(for: rows[next], of: exercise).map { Format.set($0, kind: exercise.kind, units: engine.units) }
            if exercise.kind == .weighted || exercise.kind == .bodyweight, rows[next].values.isEmpty, grey[next].counts(as: exercise.kind) {
                loggable = Loggable(row: rows[next].id, values: Format.set(grey[next], kind: exercise.kind, units: engine.units))
            }
        }

        let now = engine.library.now()
        if let clock = engine.runningClock?.row.clockStartedAt {
            timer = .clock(clock)
        } else if let start = engine.rest.startedAt, let end = engine.rest.endsAt {
            timer = .rest(start: min(start, end), end: end)
        } else if engine.rest.phase(at: now) == .paused {
            timer = .paused(remaining: engine.rest.remaining(at: now), fraction: engine.rest.fraction(at: now))
        } else {
            timer = .workout
        }
    }
}
