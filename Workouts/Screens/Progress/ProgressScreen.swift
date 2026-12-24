// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

enum ProgressPage: Hashable {
    case exercise(String), muscles, nutrition, trophies, regions, equipment

    /// Where a trophy leads.
    init?(_ subject: Track.Subject) {
        switch subject {
        case .training: return nil
        case .exercise(let id): self = .exercise(id)
        case .region: self = .regions
        case .equipment: self = .equipment
        }
    }
}

struct ProgressScreen: View {
    private typealias Page = ProgressPage

    @Environment(AppModel.self) private var app
    @State private var path: [Page] = []

    var body: some View {
        NavigationStack(path: $path) {
            overview
                .swipeBack()
                .toolbarVisibility(.hidden, for: .navigationBar)
                .navigationDestination(for: Page.self) { page in
                    switch page {
                    case .exercise(let id): ExerciseHistoryView(exerciseID: id).swipeBack()
                    case .muscles: MuscleSetsView().swipeBack()
                    case .nutrition: NutritionView().swipeBack()
                    case .trophies: TrophiesView().swipeBack()
                    case .regions: RegionTrophiesView().swipeBack()
                    case .equipment: EquipmentTrophiesView().swipeBack()
                    }
                }
        }
        #if DEBUG
        .onAppear { if let id = UserDefaults.standard.string(forKey: "exercise") { path = [["muscles": .muscles, "nutrition": .nutrition, "trophies": .trophies, "regions": .regions, "equipment": .equipment][id] ?? .exercise(id)] } }
        #endif
    }

    private var overview: some View {
        let history = app.library.history, units = app.settings.units
        let week = WeekTotals(history: history, week: app.today.week())
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Progress").type(30, .semibold, em: -0.02).accessibilityAddTraits(.isHeader)
                if !history.sessions.isEmpty {
                    let rewards = app.library.rewards, count = rewards.trophies.count
                    NavigationLink(value: Page.trophies) {
                        LevelRow(level: rewards.level) { RowValue(value: count == 1 ? String(localized: "1 trophy") : String(localized: "\(count) trophies")) }
                    }
                    .buttonStyle(.quiet)
                    .padding(.top, 12)
                }
                SectionLabel(String(localized: "This week")).padding(.top, 22).padding(.bottom, 4)
                HStack(alignment: .top, spacing: 0) {
                    Stat(value: week.workouts.formatted(), label: week.workouts == 1 ? String(localized: "workout") : String(localized: "workouts"), size: 24)
                    Stat(value: Format.hours(week.seconds), label: String(localized: "hours"), size: 24)
                    Stat(value: Format.volume(week.kg, units.weight), label: String(localized: "\(units.weight.rawValue) lifted"), size: 24)
                }
                .padding(.top, 6)
                if !history.sessions.isEmpty {
                    NavigationLink(value: Page.muscles) { muscles(history) }.buttonStyle(.quiet).padding(.top, 22)
                }
                if let average = app.nutrition.average {
                    NavigationLink(value: Page.nutrition) { nutrition(average) }.buttonStyle(.quiet).padding(.top, history.sessions.isEmpty ? 22 : 0)
                }
                SectionLabel(app.today.date().formatted(.dateTime.month(.wide))).padding(.top, 24).padding(.bottom, 4)
                MonthGrid(today: app.today, log: app.library.dayLog).padding(.top, 10)
                SectionLabel(String(localized: "Exercises")).padding(.top, 24).padding(.bottom, 4)
                let ids = history.recentExerciseIDs
                if ids.isEmpty {
                    Text("Exercises you've logged will show up here.").type(15).foregroundStyle(Palette.secondary).padding(.top, 10)
                }
                ForEach(ids, id: \.self) { id in
                    if let best = history.best(for: id) {
                        NavigationLink(value: Page.exercise(id)) { row(id, best, history) }.buttonStyle(.quiet)
                    }
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
    }

    /// The muscles trained this week, lit by how many sets each had.
    private func muscles(_ history: History) -> some View {
        let sets = MuscleSets.weeks(1, history: history, catalog: app.catalog, today: app.today)[0]
        return VStack(spacing: 10) {
            BodyMap(light: MuscleSets.light(sets), height: 210).accessibilityHidden(true)
            HStack(spacing: 12) {
                Text("Sets per muscle").type(16, .medium).frame(maxWidth: .infinity, alignment: .leading)
                RowValue()
            }
            .frame(minHeight: 52)
            .hairline()
        }
        .accessibilityElement(children: .combine)
    }

    private func nutrition(_ average: NutritionDay) -> some View {
        HStack(spacing: 12) {
            Text("Nutrition").type(16, .medium).frame(maxWidth: .infinity, alignment: .leading)
            RowValue(value: Format.daily(average))
        }
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .hairline()
        .accessibilityElement(children: .combine)
    }

    private func row(_ id: String, _ best: Headline, _ history: History) -> some View {
        let day = history.bestDay(for: id).map { Format.dayAndMonth($0, today: app.today) }
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(app.catalog[id]?.name ?? id).type(16, .medium).lineLimit(2)
                Text([best.sentence, day].compactMap { $0 }.joined(separator: " · ")).type(13, digits: true).foregroundStyle(Palette.secondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            Sparkline(values: history.headlines(for: id).suffix(7).map(\.headline.score))
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .hairline()
        .accessibilityElement(children: .combine)
    }
}

/// This month, one mark a day.
private struct MonthGrid: View {
    let today: DayKey
    let log: DayLog

    var body: some View {
        let days = today.month()
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 10) {
            ForEach(today.week(), id: \.self) { day in
                Text(day.date().formatted(.dateTime.weekday(.narrow))).type(11, .medium).foregroundStyle(Palette.placeholder)
                    .accessibilityHidden(true)
            }
            ForEach(days.indices, id: \.self) { i in
                if let day = days[i] { mark(day) } else { Color.clear.frame(height: 12).accessibilityHidden(true) }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func mark(_ day: DayKey) -> some View {
        let status = log.status(day)
        return Group {
            switch status {
            case .done: Circle().fill(Palette.accent).frame(width: 10, height: 10)
            case .rest: Capsule().fill(Palette.secondary).frame(width: 12, height: 2)
            case .missed: ring(Palette.placeholder, 1.5)
            case .planned, .inProgress: ring(Palette.primary, day == today ? 2 : 1.5)
            // Today with nothing planned still shows where in the month it is.
            case .none where day == today: ring(Palette.primary, 2)
            case .none: Circle().fill(Palette.upcoming).frame(width: 4, height: 4)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 12)
        .accessibilityElement()
        .accessibilityLabel(Text(day.date().formatted(.dateTime.weekday(.wide).day().month(.wide))))
        .accessibilityValue(Text(day == today ? String(localized: "Today, \(status.spoken)") : status.spoken))
    }

    private func ring(_ color: Color, _ width: CGFloat) -> some View {
        Circle().strokeBorder(color, lineWidth: width).frame(width: 10, height: 10)
    }
}

extension Headline {
    /// "Best set 60 lb × 10", "Best set +25 lb × 5", "Best 9 reps", "Longest 1:00", "Farthest 1.10 mi".
    var sentence: String {
        let value = Format.headline(self)
        return switch measure {
        case .bestSet: String(localized: "Best set \(value)")
        case .load where (values.weight ?? 0) != 0: String(localized: "Best set \(value)")
        case .reps, .load: String(localized: "Best \(value)")
        case .time: String(localized: "Longest \(value)")
        case .distance: String(localized: "Farthest \(value)")
        }
    }
}
