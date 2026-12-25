// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// One week at a time, each day's number on its mark. Tapping a day selects it; swiping moves to the same weekday of another week.
struct WeekStrip: View {
    @Binding var selected: DayKey
    let today: DayKey
    let log: DayLog

    @State private var week: Int?

    private static let mark: CGFloat = 40, dot: CGFloat = 5, gap: CGFloat = 6

    private func index(of day: DayKey) -> Int {
        (today.week()[0].days(until: day.week()[0]) / 7)
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(min(-4, index(of: log.firstDay))...52, id: \.self) { offset in
                    let days = today.adding(offset * 7).week()
                    HStack(spacing: 0) {
                        ForEach(days, id: \.self) { day($0) }
                    }
                    .background(alignment: .bottom) {
                        WeekMarks(days: days, log: log) { DayMark(status: $0.status, size: Self.mark, stretch: $1) }
                            .frame(height: Self.mark).padding(.bottom, Self.dot + Self.gap)
                    }
                    .padding(.horizontal, Metric.margin)
                    .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $week)
        .scrollIndicators(.hidden)
        .fixedSize(horizontal: false, vertical: true)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .haptic(.pick, on: selected)
        .onAppear { week = index(of: selected) }
        .onChange(of: week) { _, new in
            guard let new else { return }
            let shift = new - index(of: selected)
            if shift != 0 { selected = selected.adding(shift * 7) }
        }
        .onChange(of: selected) { _, new in
            if week != index(of: new) { withAnimation { week = index(of: new) } }
        }
    }

    private func day(_ day: DayKey) -> some View {
        let isSelected = day == selected, isToday = day == today
        let status = log.status(day)
        return Button { selected = day } label: {
            VStack(spacing: Self.gap) {
                Text(day.date().formatted(.dateTime.weekday(.narrow)))
                    .type(12, .medium).foregroundStyle(Palette.placeholder)
                Text(day.date().formatted(.dateTime.day()))
                    .type(17, isSelected || isToday ? .semibold : .medium, digits: true)
                    .foregroundStyle(color(status, isToday: isToday))
                    .minimumScaleFactor(0.7)
                    .frame(width: Self.mark, height: Self.mark)
                Circle().fill(isSelected ? Palette.primary : .clear).frame(width: Self.dot, height: Self.dot)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.quiet)
        .accessibilityLabel(Text(day.date().formatted(.dateTime.weekday(.wide).day().month(.wide))))
        .accessibilityValue(Text(isToday ? String(localized: "Today, \(status.spoken)") : status.spoken))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func color(_ status: DayStatus, isToday: Bool) -> Color {
        switch status {
        case .done, .rest: Palette.background
        case .missed: Palette.primary
        case .planned, .inProgress, .none: isToday ? Palette.accent : Palette.primary
        }
    }
}
