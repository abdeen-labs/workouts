// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import HealthKit

/// Writes finished workouts to Apple Health and reads body weight and nutrition, nothing else. `HeartMonitor` measures the heart rate.
final class HealthWriter: Sendable {
    private let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let energy = HKQuantityType(.activeEnergyBurned)
    private static let heartRate = HKQuantityType(.heartRate)
    static let distances: [HealthPlan.DistanceKind: HKQuantityType] = [
        .walkingRunning: HKQuantityType(.distanceWalkingRunning),
        .cycling: HKQuantityType(.distanceCycling),
        .rowing: HKQuantityType(.distanceRowing),
    ]
    private static let eaten: [(type: HKQuantityType, unit: HKUnit, value: WritableKeyPath<NutritionDay, Double?> & Sendable)] = [
        (HKQuantityType(.dietaryEnergyConsumed), .kilocalorie(), \.kcal), (HKQuantityType(.dietaryProtein), .gram(), \.protein),
        (HKQuantityType(.dietaryCarbohydrates), .gram(), \.carbs), (HKQuantityType(.dietaryFatTotal), .gram(), \.fat),
    ]
    private static var written: Set<HKSampleType> { Set([HKObjectType.workoutType(), energy] + Array(distances.values)) }

    /// Asks with Apple's own sheet. False when the user did not allow workouts to be saved.
    func requestAccess() async throws -> Bool {
        try await store.requestAuthorization(toShare: Self.written, read: Set([HKQuantityType(.bodyMass)] + Self.eaten.map(\.type)))
        return canWrite
    }

    /// For the Coach. Health never says whether reading was allowed: without it, there is simply no weight.
    func requestBodyMass() async throws {
        try await store.requestAuthorization(toShare: [], read: [HKQuantityType(.bodyMass)])
    }

    func requestNutrition() async throws {
        try await store.requestAuthorization(toShare: [], read: Set(Self.eaten.map(\.type)))
    }

    /// Without being allowed to save workouts, an app cannot run the session that measures it. The calories are
    /// measured along with it. Writing both is for `replace`: Health asks for it to put what was measured into another workout.
    func requestHeartRate() async throws -> Bool {
        try await store.requestAuthorization(toShare: [.workoutType(), Self.heartRate, Self.energy], read: [Self.heartRate, Self.energy])
        return canWrite
    }

    var canWrite: Bool { store.authorizationStatus(for: .workoutType()) == .sharingAuthorized }

    /// The newest one.
    func bodyMass() async -> BodyMass? {
        let newest = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
                                             sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let sample = try? await newest.result(for: store).first else { return nil }
        return BodyMass(kg: sample.quantity.doubleValue(for: .gramUnit(with: .kilo)), day: DayKey(sample.endDate))
    }

    /// Every weight there is, oldest first. Empty when reading was not allowed.
    func bodyMasses() async -> [BodyMass] {
        let all = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass))], sortDescriptors: [SortDescriptor(\.endDate)])
        let samples = (try? await all.result(for: store)) ?? []
        return samples.map { BodyMass(kg: $0.quantity.doubleValue(for: .gramUnit(with: .kilo)), day: DayKey($0.endDate)) }
    }

    /// What was eaten on each day from the first to the last. Empty when reading was not allowed. Health adds up a day itself,
    /// because two apps can have logged the same meal.
    func nutrition(from first: DayKey, to last: DayKey) async -> [NutritionDay] {
        let calendar = Calendar.current, start = calendar.startOfDay(for: first.date()), end = calendar.startOfDay(for: last.adding(1).date())
        var days: [DayKey: NutritionDay] = [:]
        for (type, unit, value) in Self.eaten {
            let query = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)),
                options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
            for statistics in (try? await query.result(for: store))?.statistics() ?? [] {
                guard let sum = statistics.sumQuantity()?.doubleValue(for: unit) else { continue }
                let day = DayKey(statistics.startDate)
                days[day, default: NutritionDay(day: day)][keyPath: value] = sum
            }
        }
        return Array(days.values)
    }

    /// - Parameters:
    ///   - live: The workout the heart rate was measured in, not finished yet. It is the one that is saved, because Health ties
    ///     what was measured to it.
    ///   - measured: What an earlier version of the workout had measured.
    func save(_ session: LoggedSession, catalog: Catalog, live: HKWorkoutBuilder? = nil, measured: [HKQuantitySample] = []) async throws -> HealthPlan.Activity {
        let plan = HealthPlan(session: session, catalog: catalog, bodyMassKg: await bodyMass()?.kg)
        // A session shorter than a second would be refused.
        let end = max(plan.end, plan.start + 1)
        // Every sample carries the session's id, so a correction can find and replace exactly these.
        let metadata = [HKMetadataKeyExternalUUID: session.id.uuidString]
        var measured = measured, builder = live
        // What a workout is, is fixed when it starts. One that turned out to be something else is written anew.
        if let live, live.workoutConfiguration.activityType != plan.activity.healthKit {
            live.discardWorkout()
            measured = await self.measured(HKQuery.predicateForSamples(withStart: plan.start, end: end, options: .strictStartDate))
            builder = nil
        }
        let writing: HKWorkoutBuilder
        if let builder { writing = builder } else {
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = plan.activity.healthKit
            writing = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
            try await writing.beginCollection(at: plan.start)
            measured = measured.filter { canWrite($0.quantityType) }
            if !measured.isEmpty { try await writing.addSamples(measured) }
        }
        do {
            try await writing.addMetadata(metadata)
            var samples: [HKSample] = []
            func add(_ type: HKQuantityType, _ quantity: HKQuantity) {
                guard canWrite(type) else { return }
                samples.append(HKQuantitySample(type: type, quantity: quantity, start: plan.start, end: end, metadata: metadata))
            }
            for (kind, meters) in plan.distances { add(Self.distances[kind]!, HKQuantity(unit: .meter(), doubleValue: meters)) }
            // Only when none were measured, or they would count twice.
            if writing.statistics(for: Self.energy) == nil, let kilocalories = plan.kilocalories, kilocalories > 0 {
                add(Self.energy, HKQuantity(unit: .kilocalorie(), doubleValue: kilocalories))
            }
            if !samples.isEmpty { try await writing.addSamples(samples) }
            try await writing.endCollection(at: end)
            try await writing.finishWorkout()
        } catch {
            writing.discardWorkout()
            throw error
        }
        return plan.activity
    }

    /// After a correction. Does nothing for a workout that was never saved to Health.
    func replace(_ session: LoggedSession, catalog: Catalog) async throws {
        let old = try await written(session.id)
        guard let workout = old.lazy.compactMap({ $0 as? HKWorkout }).first else { return }
        let measured = await measured(HKQuery.predicateForObjects(from: workout))
        // Without the permission the new one would lose its heart rate and calories, which are worth more than the correction.
        guard measured.allSatisfy({ canWrite($0.quantityType) }) else { return }
        _ = try await save(session, catalog: catalog, measured: measured)
        try await store.delete(old)
    }

    /// After a workout was deleted. What was measured stays, because it is not from the log.
    func delete(_ session: UUID) async throws {
        let old = try await written(session)
        if !old.isEmpty { try await store.delete(old) }
    }

    private func canWrite(_ type: HKQuantityType) -> Bool { store.authorizationStatus(for: type) == .sharingAuthorized }

    /// The workout and the samples that were written for a session.
    private func written(_ session: UUID) async throws -> [HKObject] {
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [session.uuidString]),
            HKQuery.predicateForObjects(from: .default()),
        ])
        var found: [HKObject] = []
        for type in [HKSampleType.workoutType(), Self.energy] + Array(Self.distances.values) where store.authorizationStatus(for: type) == .sharingAuthorized {
            found += try await HKSampleQueryDescriptor(predicates: [.sample(type: type, predicate: mine)], sortDescriptors: []).result(for: store)
        }
        return found
    }

    /// The heart rate and calories that came from a monitor and not from the log.
    private func measured(_ predicate: NSPredicate) async -> [HKQuantitySample] {
        var found: [HKQuantitySample] = []
        for type in [Self.heartRate, Self.energy] {
            let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
            found += ((try? await query.result(for: store)) ?? []).filter { $0.metadata?[HKMetadataKeyExternalUUID] == nil }
        }
        return found
    }
}

extension HealthPlan.Activity {
    var healthKit: HKWorkoutActivityType {
        switch self {
        case .strength: .traditionalStrengthTraining
        case .running: .running
        case .walking: .walking
        case .cycling: .cycling
        case .rowing: .rowing
        case .elliptical: .elliptical
        case .stairClimbing: .stairClimbing
        case .mixedCardio: .mixedCardio
        case .flexibility: .flexibility
        }
    }

    /// As Apple's Fitness app calls it.
    var name: String {
        switch self {
        case .strength: String(localized: "Strength Training")
        case .running: String(localized: "Running")
        case .walking: String(localized: "Walking")
        case .cycling: String(localized: "Cycling")
        case .rowing: String(localized: "Rowing")
        case .elliptical: String(localized: "Elliptical")
        case .stairClimbing: String(localized: "Stair Climbing")
        case .mixedCardio: String(localized: "Mixed Cardio")
        case .flexibility: String(localized: "Flexibility")
        }
    }
}
