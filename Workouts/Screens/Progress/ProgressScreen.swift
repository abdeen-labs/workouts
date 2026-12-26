// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

enum ProgressPage: Hashable {
    case exercise(String), workouts, muscles, nutrition, trophies, trophy(Track), lifts, regions, equipment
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
                .progressPages()
        }
        #if DEBUG
        .onAppear { if let id = UserDefaults.standard.string(forKey: "exercise") { path = [DebugPages.page(id)] } }
        #endif
    }

    private var overview: some View {
        let history = app.library.history, units = app.settings.units
        let week = WeekTotals(history: history, week: app.today.week())
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Progress").type(30, .semibold, em: -0.02).accessibilityAddTraits(.isHeader)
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
                if !history.sessions.isEmpty {
                    NavigationLink(value: Page.workouts) {
                        HStack(spacing: 12) {
                            Text("Past workouts").type(16, .medium).frame(maxWidth: .infinity, alignment: .leading)
                            RowValue(value: history.sessions.count.formatted())
                        }
                        .padding(.vertical, 8)
                        .frame(minHeight: 52)
                        .hairline()
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.quiet)
                    .padding(.top, 14)
                }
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
            BodyMap(light: MuscleSets.light(sets), height: BodyMap.week).accessibilityHidden(true)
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

extension View {
    /// The pages that Progress and Profile open.
    func progressPages() -> some View {
        navigationDestination(for: ProgressPage.self) { page in
            Group {
                switch page {
                case .exercise(let id): ExerciseHistoryView(exerciseID: id)
                case .workouts: PastWorkoutsView()
                case .muscles: MuscleSetsView()
                case .nutrition: NutritionView()
                case .trophies: TrophiesView()
                case .trophy(let track): TrophyPage(track: track)
                case .lifts: LiftTrophiesView()
                case .regions: RegionTrophiesView()
                case .equipment: EquipmentTrophiesView()
                }
            }
            .swipeBack()
        }
    }
}

/// This month, a week in each row.
private struct MonthGrid: View {
    let today: DayKey
    let log: DayLog

    var body: some View {
        let days = today.month()
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(today.week(), id: \.self) { day in
                    Text(day.date().formatted(.dateTime.weekday(.narrow))).type(11, .medium).foregroundStyle(Palette.placeholder)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(Array(stride(from: 0, to: days.count, by: 7)), id: \.self) { row(Array(days[$0..<min($0 + 7, days.count)])) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// VoiceOver reads the days one by one, also those that share a mark.
    private func row(_ days: [DayKey?]) -> some View {
        HStack(spacing: 0) {
            ForEach(days.indices, id: \.self) { i in
                if let day = days[i] { spoken(day) } else { Color.clear.accessibilityHidden(true) }
            }
        }
        .frame(height: 12)
        .overlay { WeekMarks(days: days, log: log) { mark($0, stretch: $1) } }
    }

    private func spoken(_ day: DayKey) -> some View {
        let status = log.status(day)
        return Color.clear
            .accessibilityElement()
            .accessibilityLabel(Text(day.date().formatted(.dateTime.weekday(.wide).day().month(.wide))))
            .accessibilityValue(Text(day == today ? String(localized: "Today, \(status.spoken)") : status.spoken))
    }

    @ViewBuilder private func mark(_ run: DayRun, stretch: CGFloat) -> some View {
        let isToday = run.first == today
        if run.status == .none, !isToday {
            Circle().fill(Palette.upcoming).frame(width: 4, height: 4)
        } else {
            // Today with nothing planned still shows where in the month it is.
            DayMark(status: run.status == .none ? .planned : run.status, size: 10, stretch: stretch, line: isToday ? 2 : 1.5)
        }
    }
}

extension Headline {
    /// "Best set 10 × 60 lb", "Best set 5 × +25 lb", "Best 9 reps", "Longest 1:00", "Farthest 1.10 mi".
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
