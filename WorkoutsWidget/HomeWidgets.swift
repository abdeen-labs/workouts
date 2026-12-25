// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import AppIntents
import SwiftUI
import WidgetKit

/// The Home and Lock Screen widgets read what the app wrote last.
struct WidgetDay: TimelineEntry {
    let date: Date
    let card: WidgetSnapshot.Card?
    let log: DayLog
    let picture: UIImage?

    var day: DayKey { log.today }

    init(_ date: Date, _ snapshot: WidgetSnapshot?) {
        self.date = date
        let today = DayKey(date), state = snapshot?.on(today)
        card = state?.card
        log = state?.log ?? DayLog(firstDay: today, today: today)
        picture = (state?.card?.picture ?? snapshot?.body).flatMap { name in
            WidgetSnapshot.folder.flatMap { UIImage(contentsOfFile: $0.appending(path: name).path) }
        }
    }
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetDay { WidgetDay(.now, nil) }

    func getSnapshot(in context: Context, completion: @escaping (WidgetDay) -> Void) { completion(WidgetDay(.now, .read())) }

    /// Now, and the start of each day of the coming week.
    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetDay>) -> Void) {
        let now = Date.now, snapshot = WidgetSnapshot.read(), calendar = Calendar.current
        let midnights = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }
        completion(Timeline(entries: ([now] + midnights).map { WidgetDay($0, snapshot) }, policy: .atEnd))
    }
}

// MARK: Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: DayProvider()) { TodayWidgetView(entry: $0) }
            .configurationDisplayName("Today")
            .description("Today's workout.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private struct TodayWidgetView: View {
    let entry: WidgetDay
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .systemMedium: medium
            case .accessoryRectangular: rectangular
            case .accessoryInline: Label { title } icon: { Image(systemName: entry.card?.state == .done ? "checkmark" : "dumbbell") }
            default: small
            }
        }
        .foregroundStyle(Palette.primary)
        .containerBackground(Palette.background, for: .widget)
        .environment(\.colorScheme, .dark)
        .widgetURL(WidgetLink.today.url)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            figure.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 6)
            title.font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            detail(isShort: true).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                title.font(.system(size: 20, weight: .semibold)).tracking(-0.4).lineLimit(2).minimumScaleFactor(0.8)
                detail(isShort: false).font(.system(size: 13).monospacedDigit()).foregroundStyle(Palette.secondary).lineLimit(1)
                Spacer(minLength: 0)
                if let card = entry.card, card.state == .planned, let plan = card.plan {
                    Button(intent: StartPlanIntent(plan: plan)) {
                        Text("Start").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.background)
                            .frame(maxWidth: .infinity, minHeight: 44).background(Palette.primary, in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            figure.frame(maxWidth: 140, maxHeight: .infinity)
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            title.font(.headline).lineLimit(1).widgetAccentable()
            detail(isShort: false).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var title: Text { entry.card.map { Text($0.title) } ?? Text("Nothing planned") }

    /// What is short leaves out how long it took last time.
    @ViewBuilder private func detail(isShort: Bool) -> some View {
        if let card = entry.card {
            let isDone = card.state == .done
            HStack(spacing: 5) {
                if isDone || card.state == .running {
                    Circle().fill(family == .accessoryRectangular ? Palette.primary : Palette.accent).frame(width: 7, height: 7).widgetAccentable()
                        .accessibilityLabel(isDone ? Text("Done") : Text("In progress"))
                }
                if card.state == .running, let start = card.startedAt {
                    Text(timerInterval: start...start.addingTimeInterval(3600 * 8), countsDown: false)
                } else if let detail = card.detail {
                    Text(isDone ? [detail, card.length].compactMap { $0 }.joined(separator: " · ") : detail)
                }
            }
            if !isShort, !isDone, let length = card.length { Text(length) }
        }
    }

    @ViewBuilder private var figure: some View {
        if let picture = entry.picture {
            Image(uiImage: picture).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit().accessibilityHidden(true)
        }
    }
}

// MARK: Week

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "week", provider: DayProvider()) { WeekWidgetView(entry: $0) }
            .configurationDisplayName("Streak")
            .description("Your streak and this week.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

private struct WeekWidgetView: View {
    let entry: WidgetDay
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let streak = entry.log.currentStreak()
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: "flame").font(.system(size: 14, weight: .medium)).widgetAccentable()
                        Text(streak.formatted()).font(.system(size: 22, weight: .semibold).monospacedDigit()).minimumScaleFactor(0.6)
                    }
                    .padding(6)
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 6) {
                    Label { Text("\(streak) days") } icon: { Image(systemName: "flame") }.font(.headline).widgetAccentable()
                    week(mark: 7, isOnLockScreen: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Image(systemName: "flame").font(.system(size: 26)).foregroundStyle(streak > 0 ? Palette.accent : Palette.secondary)
                            .widgetAccentable()
                        Text(streak.formatted()).font(.system(size: 40, weight: .semibold).monospacedDigit()).tracking(-0.8)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Text("day streak").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    Spacer(minLength: 0)
                    week(mark: 8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(Palette.primary)
        .containerBackground(Palette.background, for: .widget)
        .environment(\.colorScheme, .dark)
        .widgetURL(WidgetLink.progress.url)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Current streak"))
        .accessibilityValue(Text("\(streak) days"))
    }

    private func week(mark: CGFloat, isOnLockScreen: Bool = false) -> some View {
        let days = entry.day.week()
        return VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    Text(day.date().formatted(.dateTime.weekday(.narrow))).font(.system(size: 11, weight: day == entry.day ? .bold : .medium))
                        .foregroundStyle(day == entry.day ? Palette.primary : Palette.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            WeekMarks(days: days, log: entry.log) { DayMark(status: $0.status, size: mark, stretch: $1, isOnLockScreen: isOnLockScreen) }.frame(height: mark)
        }
    }
}
