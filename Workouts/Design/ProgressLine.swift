// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// How far along something is. What is filled is what the user did.
struct ProgressLine: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(Palette.upcoming)
            Capsule().fill(Palette.accent).frame(width: fraction > 0 ? max(proxy.size.height, proxy.size.width * fraction) : 0)
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// The same as a ring, around something.
struct ProgressRing: View {
    let fraction: Double
    var width: CGFloat = 3

    var body: some View {
        ZStack {
            Circle().strokeBorder(Palette.upcoming, lineWidth: width)
            Circle().inset(by: width / 2).trim(from: 0, to: fraction).stroke(Palette.accent, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // The round end would show as a dot.
                .opacity(fraction > 0 ? 1 : 0)
        }
        .accessibilityHidden(true)
    }
}
