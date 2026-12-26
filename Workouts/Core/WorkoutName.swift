// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What a new workout is called until the user calls it something else.
enum WorkoutName {
    /// After where its muscles are: "Upper Body", or "Upper Body 2" when there is one already. Nil without exercises.
    static func suggested(for exercises: [Exercise], taken: [String]) -> String? {
        guard !exercises.isEmpty else { return nil }
        let name = base(exercises)
        let used = Set(taken.map { $0.lowercased() })
        guard used.contains(name.lowercased()) else { return name }
        return (2...).lazy.map { "\(name) \($0)" }.first { !used.contains($0.lowercased()) }
    }

    private static func base(_ exercises: [Exercise]) -> String {
        let lifts = exercises.filter { $0.category != "cardio" }
        guard !lifts.isEmpty else { return String(localized: "Cardio") }
        // One with muscles on both sides, or on none, says nothing about which half it is.
        let halves = lifts.compactMap { exercise -> Bool? in
            let sides = Set(exercise.primaryMuscles.compactMap(MuscleGroup.init(slug:)).map(\.isBelowHips))
            return sides.count == 1 ? sides.first : nil
        }
        if !halves.isEmpty, halves.allSatisfy({ $0 }) { return String(localized: "Lower Body") }
        if !halves.isEmpty, halves.allSatisfy({ !$0 }) { return String(localized: "Upper Body") }
        return String(localized: "Full Body")
    }
}
