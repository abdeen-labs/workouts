// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// A week's marks, each in the middle of its day. Days that join share one, which reaches from the first day's to the last day's.
struct WeekMarks<Mark: View>: View {
    /// Up to seven. The days a month does not have at its start are nil.
    let days: [DayKey?]
    let log: DayLog
    /// Gets how much longer than a single day's the mark is.
    @ViewBuilder let mark: (DayRun, CGFloat) -> Mark

    var body: some View {
        GeometryReader { space in
            let width = space.size.width / 7
            HStack(spacing: 0) {
                ForEach(log.runs(days.compactMap { $0 })) { run in
                    mark(run, width * CGFloat(run.count - 1)).frame(width: width * CGFloat(run.count), height: space.size.height)
                }
            }
            .padding(.leading, width * CGFloat(days.prefix { $0 == nil }.count))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What happened on a day, or on days in a row, the same wherever a week is shown. A ring is a workout that is still to be done.
struct DayMark: View {
    let status: DayStatus
    let size: CGFloat
    var stretch: CGFloat = 0
    var line: CGFloat = 1.5
    /// The Lock Screen has no orange and would show it dim. Workouts are white there, and rest days gray to tell them apart.
    var isOnLockScreen = false

    var body: some View {
        Group {
            switch status {
            case .done: Capsule(style: .circular).fill(isOnLockScreen ? Palette.primary : Palette.accent)
            case .rest: Capsule(style: .circular).fill(isOnLockScreen ? Palette.secondary : Palette.primary)
            case .missed: Capsule(style: .circular).fill(Palette.missed)
            case .planned, .inProgress: Capsule(style: .circular).strokeBorder(Palette.primary, lineWidth: line)
            case .none: Color.clear
            }
        }
        .frame(width: size + stretch, height: size)
    }
}

extension DayStatus {
    var spoken: String {
        switch self {
        case .done: String(localized: "Done")
        case .rest: String(localized: "Rest day")
        case .planned: String(localized: "Planned")
        case .missed: String(localized: "Missed")
        case .inProgress: String(localized: "In progress")
        case .none: String(localized: "Nothing planned")
        }
    }
}
