// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// A trophy: a weight plate with its number on it. Orange once it is earned.
struct TrophyPlate: View {
    let amount: Amount
    let goal: Goal
    var isEarned = true
    var size: CGFloat = 92

    var body: some View {
        let (number, unit) = Format.plate(amount, goal)
        let ink = isEarned ? Palette.background : Palette.secondary
        ZStack {
            Plate().fill(isEarned ? Palette.accent : Palette.key, style: FillStyle(eoFill: true))
            Circle().strokeBorder(ink.opacity(isEarned ? 0.45 : 0.25), lineWidth: max(1, size * 0.018)).padding(size * 0.07)
            Text(number)
                .font(.system(size: size * 0.25, weight: .bold).monospacedDigit()).tracking(-size * 0.006)
                .frame(width: size * 0.62)
                .offset(y: -size * 0.215)
            Text(unit)
                .font(.system(size: size * 0.135, weight: .semibold))
                .frame(width: size * 0.6)
                .offset(y: size * 0.2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(ink)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// A disc with the hole for the bar.
    private struct Plate: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path(ellipseIn: rect)
            let hole = rect.width * 0.13
            path.addEllipse(in: CGRect(x: rect.midX - hole / 2, y: rect.midY - hole / 2, width: hole, height: hole))
            return path
        }
    }
}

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
