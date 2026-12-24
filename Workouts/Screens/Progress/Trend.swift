// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Charts
import SwiftUI

/// The last few sessions of an exercise as a small line, with the newest in orange.
struct Sparkline: View {
    let values: [Double]

    var body: some View {
        GeometryReader { proxy in
            let points = points(in: proxy.size)
            Path { $0.addLines(points) }
                .stroke(Palette.primary, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
            if let last = points.last {
                Circle().fill(Palette.accent).frame(width: 5, height: 5).position(last)
            }
        }
        .frame(width: 64, height: 24)
        .accessibilityHidden(true)
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard let low = values.min(), let high = values.max() else { return [] }
        let inset: CGFloat = 3, height = size.height - inset * 2
        return values.enumerated().map { i, value in
            let x = values.count == 1 ? size.width : size.width * CGFloat(i) / CGFloat(values.count - 1)
            let y = high == low ? size.height / 2 : inset + height * (1 - (value - low) / (high - low))
            return CGPoint(x: x, y: y)
        }
    }
}

/// An exercise's measure, one point per session.
struct TrendChart: View {
    let points: [(session: LoggedSession, headline: Headline)]
    let units: UnitPreference
    /// Off when the numbers rest on a body weight nobody entered. The line still rises and falls with the sets.
    var showsScale = true
    @Environment(AppModel.self) private var app

    var body: some View {
        let values = points.map { $0.headline.number(in: units) }
        let low = values.min() ?? 0, high = values.max() ?? 0
        // Room above and below, so a flat line sits in the middle and the last point is not cut.
        let room = max((high - low) * 0.14, high == low ? max(1, high * 0.1) : 0)
        let bottom = max(0, low - room), top = high + room
        VStack(spacing: 14) {
            Chart {
                ForEach([bottom, (bottom + top) / 2, top], id: \.self) { line in
                    RuleMark(y: .value(Text(spokenMeasure), line))
                        .foregroundStyle(Palette.hairline)
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .annotation(position: .top, alignment: .trailing, spacing: 2, overflowResolution: .init(x: .disabled, y: .disabled)) {
                            if showsScale { Text(axis(line)).type(11, digits: true).foregroundStyle(Palette.secondary) }
                        }
                }
                ForEach(Array(values.enumerated()), id: \.offset) { i, value in
                    LineMark(x: .value(Text("Session"), i), y: .value(Text(spokenMeasure), value))
                        .foregroundStyle(Palette.primary)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                if let last = values.indices.last {
                    PointMark(x: .value(Text("Session"), last), y: .value(Text(spokenMeasure), values[last]))
                        .foregroundStyle(Palette.accent).symbolSize(50)
                }
            }
            .chartXScale(domain: 0...max(1, values.count - 1), range: .plotDimension(padding: 8))
            .chartYScale(domain: bottom...top)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 112)
            .padding(.top, 18)
            HStack {
                if let first = points.first, let last = points.last {
                    Text(month(first.session.day))
                    Spacer()
                    if month(first.session.day) != month(last.session.day) { Text(month(last.session.day)) }
                }
            }
            .type(11).foregroundStyle(Palette.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken))
    }

    /// Where the line starts and ends. Every session is listed below it anyway.
    private var spoken: String {
        guard let first = points.first, let last = points.last else { return "" }
        return String(localized: """
            \(points.count) sessions, from \(Format.headline(first.headline)) on \(Format.shortDay(first.session.day, today: app.today)) \
            to \(Format.headline(last.headline)) on \(Format.shortDay(last.session.day, today: app.today))
            """)
    }

    private var measure: Headline.Measure { points.last?.headline.measure ?? .reps }

    private var spokenMeasure: String {
        switch measure {
        case .bestSet, .load: String(localized: "Estimated one-rep max")
        case .reps: String(localized: "Reps")
        case .time: String(localized: "Time")
        case .distance: String(localized: "Distance")
        }
    }

    private func axis(_ value: Double) -> String {
        switch measure {
        case .bestSet, .load, .reps: Format.grouped(value)
        case .time: Format.clock(Int(value.rounded()))
        case .distance: value >= 20 ? Format.grouped(value) : value.formatted(.number.precision(.fractionLength(2)))
        }
    }

    private func month(_ day: DayKey) -> String { Format.month(day, today: app.today) }
}
