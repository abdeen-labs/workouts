// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The goals of the week side by side.
struct WeekGoalRings: View {
    let goals: [WeekGoal]

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(goals) { goal in
                VStack(spacing: 0) {
                    ProgressRing(fraction: goal.fraction, width: 4)
                        .overlay { Icon(goal.isReached ? "checkmark" : goal.kind.icon, size: 18).foregroundStyle(goal.isReached ? Palette.accent : Palette.secondary) }
                        .frame(width: 52, height: 52)
                    Text(goal.isReached ? goal.count.formatted() : goal.progress).type(15, .semibold, digits: true).padding(.top, 8)
                    Text(goal.unit).type(13).foregroundStyle(Palette.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// One goal in words, and the XP for it.
struct WeekGoalRow: View {
    let goal: WeekGoal

    var body: some View {
        HStack(spacing: 16) {
            ProgressRing(fraction: goal.fraction, width: 4)
                .overlay { Icon(goal.isReached ? "checkmark" : goal.kind.icon, size: 16).foregroundStyle(goal.isReached ? Palette.accent : Palette.secondary) }
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(goal.title).type(16, .medium)
                Text(goal.progress).type(13, digits: true).foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            XPLabel(xp: Rewards.XP.goal, isEarned: goal.isReached)
        }
        .padding(.vertical, 10)
        .hairline()
        .accessibilityElement(children: .combine)
    }
}

/// "+50 XP", in orange once it is earned.
struct XPLabel: View {
    let xp: Int
    var isEarned = true

    var body: some View {
        Text("+\(xp.formatted()) XP").type(15, .semibold, digits: true).foregroundStyle(isEarned ? Palette.accent : Palette.placeholder)
    }
}

extension WeekGoal {
    /// "3 of 4".
    var progress: String { String(localized: "\(min(count, target)) of \(target)") }

    /// Of the number that is shown last: what was done once it is reached, and before that what it takes.
    var unit: String {
        let isOne = (isReached ? count : target) == 1
        return switch kind {
        case .days: isOne ? String(localized: "day") : String(localized: "days")
        case .sets: String(localized: "sets")
        case .muscles: isOne ? String(localized: "muscle group") : String(localized: "muscle groups")
        }
    }

    var title: String {
        switch kind {
        case .days: target == 1 ? String(localized: "Train on 1 day") : String(localized: "Train on \(target) days")
        case .sets: String(localized: "Do \(target) sets")
        case .muscles: String(localized: "Train \(target) muscle groups")
        }
    }
}

extension WeekGoal.Kind {
    var icon: String {
        switch self {
        case .days: "calendar"
        case .sets: "square.stack.3d.up"
        case .muscles: "figure.strengthtraining.traditional"
        }
    }
}
