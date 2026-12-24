// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// How much each muscle was trained: one for every set that works it, and half of one where it only helps. Warm-ups, cardio
/// and stretches do not count.
enum MuscleSets {
    /// Sets a week from which a muscle is lit in full.
    static let full = 10.0

    static func count(_ sessions: some Sequence<LoggedSession>, catalog: Catalog) -> [MuscleGroup: Double] {
        var sets: [MuscleGroup: Double] = [:]
        for exercise in sessions.lazy.flatMap(\.exercises) where exercise.kind != .cardio {
            guard let info = catalog[exercise.exerciseID], !info.isStretch else { continue }
            let count = Double(exercise.workingSets.count)
            let primary = Set(info.primaryMuscles.compactMap(MuscleGroup.init(slug:)))
            for muscle in primary { sets[muscle, default: 0] += count }
            for muscle in Set(info.secondaryMuscles.compactMap(MuscleGroup.init(slug:))).subtracting(primary) { sets[muscle, default: 0] += count / 2 }
        }
        return sets.filter { $0.value > 0 }
    }

    /// The last weeks up to the one `today` is in, oldest first.
    static func weeks(_ count: Int, history: History, catalog: Catalog, today: DayKey) -> [[MuscleGroup: Double]] {
        let first = today.week()[0]
        return (0..<count).reversed().map { back in
            let start = first.adding(-7 * back), end = start.adding(6)
            return self.count(history.sessions.filter { $0.day >= start && $0.day <= end }, catalog: catalog)
        }
    }

    /// For the body map: the dataset's muscles and how strongly each is lit.
    static func light(_ sets: [MuscleGroup: Double]) -> [String: Double] {
        var light: [String: Double] = [:]
        for (muscle, count) in sets { for slug in muscle.slugs { light[slug] = max(0.2, min(1, count / full)) } }
        return light
    }
}
