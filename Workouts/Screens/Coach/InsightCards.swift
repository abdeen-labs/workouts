// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// What stands out in the log, each with its number in large. Exercises take the whole width, the rest stand in pairs.
struct InsightCards: View {
    let insights: [Insight]
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let wide = insights.filter { $0.kind == .rising }, small = insights.filter { $0.kind != .rising }
        let perRow = textSize.isAccessibilitySize ? 1 : 2
        VStack(spacing: 10) {
            ForEach(wide) { InsightCard(insight: $0) }
            ForEach(Array(stride(from: 0, to: small.count, by: perRow)), id: \.self) { start in
                HStack(spacing: 10) {
                    ForEach(small[start..<min(start + perRow, small.count)]) { InsightCard(insight: $0) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct InsightCard: View {
    let insight: Insight

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(insight.title).type(16, .medium).frame(maxWidth: .infinity, alignment: .leading)
                if let unit = insight.unit { Text(unit).type(13).foregroundStyle(Palette.secondary) }
            }
            Text(figures).type(30, .semibold, em: -0.02, digits: true).lineLimit(1).minimumScaleFactor(0.5).padding(.top, 12)
            Text(insight.caption).type(13).foregroundStyle(Palette.secondary).padding(.top, 2)
        }
        .multilineTextAlignment(.leading)
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.sheet, in: .rect(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// One text, so all of them shrink alike when they do not fit. The newest stands out.
    private var figures: AttributedString {
        var text = AttributedString(insight.figures.dropLast().map { $0 + "   " }.joined())
        text.foregroundColor = Palette.placeholder
        return text + AttributedString(insight.figures.last ?? "")
    }
}
