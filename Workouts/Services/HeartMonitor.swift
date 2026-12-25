// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import HealthKit

/// Where the heart rate of the running workout comes from.
@MainActor
protocol HeartSource: AnyObject {
    func start(_ activity: HealthPlan.Activity, at start: Date, _ read: @escaping (HeartReading) -> Void)
    /// Ends the workout it was measured in and hands it over, to be saved or discarded. Nil when there was none.
    func end() async -> HKWorkoutBuilder?
}

/// AirPods Pro 3 and other monitors connected to the iPhone measure the heart rate only while a workout session runs, so this runs one.
/// `HealthWriter` saves its workout, with what was logged in it.
@MainActor
final class HeartMonitor: NSObject, HeartSource {
    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var read: ((HeartReading) -> Void)?
    /// Sessions start and end one after the other, because iOS runs one at a time.
    private var work: Task<Void, Never>?

    func start(_ activity: HealthPlan.Activity, at start: Date, _ read: @escaping (HeartReading) -> Void) {
        self.read = read
        let before = work
        work = Task {
            await before?.value
            // iOS keeps the session when the app is closed in the middle of a workout.
            if let old = try? await store.recoverActiveWorkoutSession(), old.state == .running { follow(old) } else { await begin(activity, at: start) }
        }
    }

    func end() async -> HKWorkoutBuilder? {
        read = nil
        let before = work
        let ending = Task { () -> HKLiveWorkoutBuilder? in
            await before?.value
            guard let session else { return nil }
            self.session = nil
            session.stopActivity(with: .now)
            // The last readings arrive until it has stopped.
            for _ in 0..<30 where session.state != .stopped { try? await Task.sleep(for: .milliseconds(100)) }
            session.end()
            let builder = session.associatedWorkoutBuilder()
            return builder.startDate == nil ? nil : builder
        }
        work = Task { _ = await ending.value }
        return await ending.value
    }

    private func begin(_ activity: HealthPlan.Activity, at start: Date) async {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = activity.healthKit
        configuration.locationType = .indoor
        // Fails without the permission to save workouts. Then there is no heart rate, and the workout goes on.
        guard let session = try? HKWorkoutSession(healthStore: store, configuration: configuration) else { return }
        let builder = follow(session)
        session.startActivity(with: start)
        try? await builder.beginCollection(at: start)
    }

    @discardableResult
    private func follow(_ session: HKWorkoutSession) -> HKLiveWorkoutBuilder {
        let builder = session.associatedWorkoutBuilder()
        session.delegate = self
        builder.delegate = self
        let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: session.workoutConfiguration)
        // A distance is what the user reads off the machine, not what the phone makes of the steps.
        for type in HealthWriter.distances.values { source.disableCollection(for: type) }
        builder.dataSource = source
        self.session = session
        return builder
    }
}

/// HealthKit calls these on a queue of its own.
extension HeartMonitor: HKLiveWorkoutBuilderDelegate, HKWorkoutSessionDelegate {
    nonisolated func workoutBuilder(_ builder: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard types.contains(type), let statistics = builder.statistics(for: type), let newest = statistics.mostRecentQuantity(),
              let date = statistics.mostRecentQuantityDateInterval()?.end else { return }
        let reading = HeartReading(date: date, bpm: Int(newest.doubleValue(for: .count().unitDivided(by: .minute())).rounded()))
        Task { @MainActor in read?(reading) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ builder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutSession(_ session: HKWorkoutSession, didChangeTo state: HKWorkoutSessionState, from old: HKWorkoutSessionState, date: Date) {}

    nonisolated func workoutSession(_ session: HKWorkoutSession, didFailWithError error: any Error) {}
}
