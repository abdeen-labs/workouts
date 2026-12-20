// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// One week at a time. Tapping a day selects it; swiping moves to the same weekday of another week.
struct WeekStrip: View {
    @Binding var selected: DayKey
    let today: DayKey
    let log: DayLog

    @State private var week: Int?

    private func index(of day: DayKey) -> Int {
        (today.week()[0].days(until: day.week()[0]) / 7)
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(min(-4, index(of: log.firstDay))...52, id: \.self) { offset in
                    HStack(spacing: 0) {
                        ForEach(today.adding(offset * 7).week(), id: \.self) { day($0) }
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
            VStack(spacing: 6) {
                Text(day.date().formatted(.dateTime.weekday(.narrow)))
                    .type(12, .medium).foregroundStyle(Palette.placeholder)
                Text(day.date().formatted(.dateTime.day()))
                    .type(17, isSelected || isToday ? .semibold : .medium, digits: true)
                    .foregroundStyle(isSelected ? Palette.background : isToday ? Palette.accent : Palette.primary)
                    .minimumScaleFactor(0.7)
                    .frame(width: 40, height: 40)
                    .background { if isSelected { Circle().fill(Palette.primary) } }
                DayMark(status: status)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.quiet)
        .accessibilityLabel(Text(day.date().formatted(.dateTime.weekday(.wide).day().month(.wide))))
        .accessibilityValue(Text(isToday ? String(localized: "Today, \(status.spoken)") : status.spoken))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
