// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// What happened on a day, the same wherever days are shown.
struct DayMark: View {
    let status: DayStatus
    var scale: CGFloat = 1
    /// White on the Lock Screen, which has no orange and would show it dim.
    var done = Palette.accent

    var body: some View {
        Group {
            switch status {
            case .done: Circle().fill(done).frame(width: 6 * scale, height: 6 * scale)
            case .rest: Capsule().fill(Palette.secondary).frame(width: 12 * scale, height: 2 * scale)
            case .planned, .inProgress: ring(Palette.primary)
            case .missed: ring(Palette.placeholder)
            case .none: Color.clear.frame(width: 6 * scale, height: 6 * scale)
            }
        }
        .frame(height: 6 * scale)
        .accessibilityHidden(true)
    }

    private func ring(_ color: Color) -> some View {
        Circle().strokeBorder(color, lineWidth: 1.5 * min(scale, 1.2)).frame(width: 6 * scale, height: 6 * scale)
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
