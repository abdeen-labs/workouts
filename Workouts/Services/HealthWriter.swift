// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import HealthKit

/// Writes finished workouts to Apple Health and reads body weight and nutrition, nothing else.
final class HealthWriter: Sendable {
    private let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let energy = HKQuantityType(.activeEnergyBurned)
    private static let distances: [HealthPlan.DistanceKind: HKQuantityType] = [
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

    func save(_ session: LoggedSession, catalog: Catalog) async throws -> HealthPlan.Activity {
        let plan = HealthPlan(session: session, catalog: catalog, bodyMassKg: await bodyMass()?.kg)
        // A session shorter than a second would be refused.
        let end = max(plan.end, plan.start + 1)
        // Every sample carries the session's id, so a correction can find and replace exactly these.
        let metadata = [HKMetadataKeyExternalUUID: session.id.uuidString]

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = plan.activity.healthKit
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        try await builder.beginCollection(at: plan.start)
        try await builder.addMetadata(metadata)
        var samples: [HKSample] = []
        func add(_ type: HKQuantityType, _ quantity: HKQuantity) {
            guard store.authorizationStatus(for: type) == .sharingAuthorized else { return }
            samples.append(HKQuantitySample(type: type, quantity: quantity, start: plan.start, end: end, metadata: metadata))
        }
        for (kind, meters) in plan.distances { add(Self.distances[kind]!, HKQuantity(unit: .meter(), doubleValue: meters)) }
        if let kilocalories = plan.kilocalories, kilocalories > 0 { add(Self.energy, HKQuantity(unit: .kilocalorie(), doubleValue: kilocalories)) }
        if !samples.isEmpty { try await builder.addSamples(samples) }
        try await builder.endCollection(at: end)
        try await builder.finishWorkout()
        return plan.activity
    }

    /// After a correction. Does nothing for a workout that was never saved to Health.
    func replace(_ session: LoggedSession, catalog: Catalog) async throws {
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [session.id.uuidString]),
            HKQuery.predicateForObjects(from: .default()),
        ])
        guard try await store.deleteObjects(of: .workoutType(), predicate: mine) > 0 else { return }
        for type in [Self.energy] + Array(Self.distances.values) where store.authorizationStatus(for: type) == .sharingAuthorized {
            _ = try await store.deleteObjects(of: type, predicate: mine)
        }
        _ = try await save(session, catalog: catalog)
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
