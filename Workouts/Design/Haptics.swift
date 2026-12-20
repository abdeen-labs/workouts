// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// What things feel like. One name for each kind of event, so the same thing feels the same everywhere.
enum Haptic {
    /// Another one of several: a tab, a day, a page, an exercise ticked.
    case pick
    /// A key on the number pad.
    case key
    /// A button that does something right here.
    case press
    /// Something comes loose under the finger: a row to move, a delete button about to fire.
    case grab
    /// It lands.
    case drop
    /// A set is in, a clock starts or stops.
    case log
    /// Done and saved, or the rest is over.
    case success
    case failure

    var feedback: SensoryFeedback {
        switch self {
        case .pick: .selection
        case .key: .impact(weight: .light, intensity: 0.6)
        case .press: .impact(weight: .light)
        case .grab: .impact(weight: .medium)
        case .drop: .impact(flexibility: .soft, intensity: 0.8)
        case .log: .impact(flexibility: .rigid)
        case .success: .success
        case .failure: .error
        }
    }
}

extension View {
    /// Each time `trigger` changes.
    func haptic(_ haptic: Haptic, on trigger: some Equatable) -> some View {
        sensoryFeedback(haptic.feedback, trigger: trigger)
    }

    /// When `trigger` changes, what `choose` says about the old and new value. Nil is nothing.
    func haptic<T: Equatable>(on trigger: T, _ choose: @escaping (T, T) -> Haptic?) -> some View {
        sensoryFeedback(trigger: trigger) { choose($0, $1)?.feedback }
    }
}
