// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

struct TodayView: View {
    private enum Sheet: Identifiable {
        case profile
        case add(DayKey, replacing: PlanItem?)
        case change(PlanItem)
        case session(UUID)

        var id: String {
            switch self {
            case .profile: "profile"
            case .add(let day, let item): "add \(day) \(item?.id.uuidString ?? "")"
            case .change(let item): "change \(item.id)"
            case .session(let id): "session \(id)"
            }
        }
    }

    private struct Plans: Equatable { let day: DayKey; let ids: [UUID] }

    private enum Card: Identifiable {
        case done(LoggedSession)
        case plan(PlanItem)
        case add

        var id: String {
            switch self {
            case .done(let session): session.id.uuidString
            case .plan(let item): item.id.uuidString
            case .add: "add"
            }
        }
    }

    @Environment(AppModel.self) private var app
    @State private var sheet: Sheet?
    @State private var page: String?

    private var day: DayKey { app.selectedDay ?? app.today }

    var body: some View {
        let log = app.library.dayLog
        VStack(spacing: 0) {
            header(streak: log.currentStreak()).padding(.horizontal, Metric.margin)
            WeekStrip(selected: Binding { day } set: { app.selectedDay = $0 }, today: app.today, log: log)
                .padding(.top, 28)
            cards
        }
        .onChange(of: day) { page = nil }
        // Something was put on the day that is shown, or taken off it.
        .haptic(on: Plans(day: day, ids: app.library.openPlans(on: day).map(\.id))) { $0.day == $1.day ? .drop : nil }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .profile: ProfileSheet()
            case .add(let day, let item): AddSheet(day: day, replacing: item)
            case .change(let item): ChangePlanSheet(item: item) { self.sheet = .add(item.day, replacing: item) }
            case .session(let id): SessionSheet(id: id)
            }
        }
    }

    private func header(streak: Int) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.relativeDay(day, today: app.today)).type(14, .medium).foregroundStyle(Palette.secondary)
                Text(Format.longDay(day, today: app.today)).type(30, .semibold, em: -0.02).lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 12)
            HStack(spacing: 14) {
                HStack(spacing: 4) {
                    Icon("flame", size: 18).foregroundStyle(streak > 0 ? Palette.accent : Palette.secondary)
                    Text(streak.formatted()).type(17, .semibold, digits: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Current streak"))
                .accessibilityValue(Text("\(streak) days"))
                Button { sheet = .profile } label: { Avatar(size: 44) }
                    .buttonStyle(.quiet)
                    .accessibilityLabel(Text("Profile"))
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .padding(.top, 5)
    }

    // MARK: Cards

    private var content: [Card] {
        let done = app.library.history.sessions(on: day).map(Card.done)
        let plans = app.library.openPlans(on: day)
        // A day that was used for something else does not need its leftover plan shown.
        let open = day < app.today && !done.isEmpty ? [] : plans.map(Card.plan)
        let cards = done + open
        let canAdd = DayRules.canChangePlan(day, today: app.today) && !cards.isEmpty && !plans.contains(where: \.isRest)
        return canAdd ? cards + [.add] : cards
    }

    @ViewBuilder private var cards: some View {
        let content = content
        if content.isEmpty {
            nothing.padding(.horizontal, Metric.margin).padding(.bottom, 16)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(content) { card in
                        view(card)
                            .padding(.horizontal, Metric.margin)
                            .containerRelativeFrame(.horizontal)
                            .frame(maxHeight: .infinity)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            .scrollDisabled(content.count == 1)
            .haptic(.pick, on: content.firstIndex { $0.id == page } ?? 0)
            .onChange(of: content.map(\.id)) { old, new in
                // Shows what was just added instead of the page it was added from.
                if let added = new.first(where: { !old.contains($0) && $0 != Card.add.id }) { withAnimation(.snappy) { page = added } }
            }
            .id(day)
            ZStack {
                // Also for one workout and the page that adds another: nothing else says there is more to the side.
                if content.count > 1 { PageDots(count: content.count, index: content.firstIndex { $0.id == page } ?? 0) }
            }
            .frame(height: content.count > 1 ? 30 : 16)
        }
    }

    @ViewBuilder private func view(_ card: Card) -> some View {
        switch card {
        case .add: nothingMore
        case .done(let session):
            CardLayout(exercises: session.exercises.compactMap { app.catalog[$0.exerciseID] }, title: Text(session.name),
                       detail: Text(verbatim: "\(Format.exercises(session.exercises.count)) · \(Format.minutes(session.duration))")) {
                Button("View workout") { sheet = .session(session.id) }.buttonStyle(.wide(.outline))
            }
        case .plan(let item): plan(item)
        }
    }

    @ViewBuilder private func plan(_ item: PlanItem) -> some View {
        let canStart = !item.isRest && DayRules.canStart(item.day, today: app.today)
        let canChange = DayRules.canChangePlan(item.day, today: app.today)
        Group {
            if item.isRest {
                Message(title: "Rest day", detail: item.day < app.today ? nil : "Rest days count toward your streak.") { EmptyView() }
            } else {
                CardLayout(exercises: item.exerciseIDs.compactMap { app.catalog[$0] }, title: Text(item.name), detail: Text(detail(item))) {
                    if canStart { Button("Start") { app.start(item) }.buttonStyle(.wide) }
                }
            }
        }
        .contentShape(.rect)
        .onTapGesture { if canChange, !canStart { sheet = .change(item) } }
        .onLongPressGesture { if canChange { sheet = .change(item) } }
        .accessibilityAction(named: Text("Change plan")) { if canChange { sheet = .change(item) } }
    }

    private func detail(_ item: PlanItem) -> String {
        let count = Format.exercises(item.exerciseIDs.count)
        if item.day < app.today { return String(localized: "\(count) · not completed") }
        guard let last = item.workoutID.flatMap(app.library.history.last(workoutID:)) else { return count }
        return String(localized: "\(count) · last time \(Format.minutes(last.duration))")
    }

    @ViewBuilder private var nothing: some View {
        if DayRules.canChangePlan(day, today: app.today) {
            Message(title: "Nothing planned", detail: "Add a workout or a rest day.") { addButton }
        } else {
            Message(title: "Nothing logged", detail: nil) { EmptyView() }
        }
    }

    private var nothingMore: some View {
        Message(title: "Anything else?", detail: "Add another workout to this day.") { addButton }
    }

    private var addButton: some View {
        Button("Add") { sheet = .add(day, replacing: nil) }.buttonStyle(.wide(.outline))
    }
}

/// Two centered lines under the figure, with nothing on it lit, and a button at the bottom.
struct Message<Action: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey?
    @ViewBuilder var action: Action

    var body: some View { CardLayout(exercises: [], title: Text(title), detail: detail.map { Text($0) }) { action } }
}

/// The body map, the workout's name and one line, with a button at the bottom.
private struct CardLayout<Action: View>: View {
    let exercises: [Exercise]
    let title: Text
    let detail: Text?
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                content(map: BodyMap.card)
                content(map: 220)
                content(map: 150)
            }
            .frame(maxHeight: .infinity)
            action
        }
    }

    private func content(map: CGFloat) -> some View {
        VStack(spacing: 20) {
            BodyMap(exercises: exercises, height: map).accessibilityHidden(exercises.isEmpty)
            VStack(spacing: 6) {
                title.type(26, .semibold, em: -0.02).lineLimit(2)
                if let detail { detail.type(15, digits: true).foregroundStyle(Palette.secondary) }
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PageDots: View {
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                Circle().fill(i == index ? Palette.primary : Palette.grabber).frame(width: 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Page \(index + 1) of \(count)"))
    }
}
