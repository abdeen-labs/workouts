// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The day that is picked, with what is planned or done on it, and below it the user's workouts to start or to put on that day.
struct TodayView: View {
    private enum Sheet: Identifiable {
        case workout(WorkoutTask)
        case session(UUID)

        var id: String {
            switch self {
            case .workout(let task): "workout \(task.id)"
            case .session(let id): "session \(id)"
            }
        }
    }

    private struct Plans: Equatable { let day: DayKey; let ids: [UUID] }

    @Environment(AppModel.self) private var app
    @State private var sheet: Sheet?
    @State private var building: BuilderTask?

    private var library: Library { app.library }
    private var day: DayKey { app.selectedDay ?? app.today }

    var body: some View {
        let log = library.dayLog
        ScrollView {
            VStack(spacing: 0) {
                header(streak: log.currentStreak()).padding(.horizontal, Metric.margin)
                WeekStrip(selected: Binding { day } set: { app.selectedDay = $0 }, today: app.today, log: log)
                    .padding(.top, 24)
                VStack(spacing: 0) {
                    onTheDay
                    if day == app.today, !library.workouts.isEmpty { goals.padding(.top, 30) }
                    if DayRules.canChangePlan(day, today: app.today) { choices.padding(.top, 28) }
                }
                .padding(.horizontal, Metric.margin)
                .padding(.top, 18)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        // Something was put on the day that is shown, or taken off it.
        .haptic(on: Plans(day: day, ids: library.openPlans(on: day).map(\.id))) { $0.day == $1.day ? .drop : nil }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .workout(let task): WorkoutPage(task: task)
            case .session(let id): SessionSheet(id: id)
            }
        }
        .fullScreenCover(item: $building) { BuilderView(workout: $0.workout) { _ in } }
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
                let level = library.rewards.level
                Button { app.tab = .profile } label: { LevelAvatar(size: 48, level: level) }
                    .buttonStyle(.quiet)
                    .accessibilityLabel(Text("Profile"))
                    .accessibilityValue(Text("Level \(level.number)"))
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .padding(.top, 5)
    }

    // MARK: The day

    /// What is next is large. What is done already and what comes after it are rows.
    @ViewBuilder private var onTheDay: some View {
        let done = library.history.sessions(on: day)
        // A day that was used for something else does not need its leftover plan shown.
        let plans = day < app.today && !done.isEmpty ? [] : library.openPlans(on: day)
        VStack(spacing: 10) {
            if let next = plans.first {
                ForEach(done) { row($0) }
                if next.isRest { rest(next) } else { planned(next).padding(.top, done.isEmpty ? 0 : 14) }
                ForEach(plans.dropFirst()) { row($0) }
            } else if let last = done.last {
                ForEach(done.dropLast()) { row($0) }
                finished(last).padding(.top, done.count > 1 ? 14 : 0)
            } else if library.workouts.isEmpty, day >= app.today {
                VStack(spacing: 20) {
                    Message(title: "No workouts yet", detail: "Create a workout and add your exercises.") { EmptyView() }
                    Button("New workout") { building = .new }.buttonStyle(.wide)
                }
            } else {
                Text(day < app.today ? "Nothing logged" : "Nothing planned").type(22, .semibold, em: -0.01).foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
    }

    private func planned(_ item: PlanItem) -> some View {
        let task = WorkoutTask(item)
        return VStack(spacing: 18) {
            DayCard(exercises: exercises(item.exerciseIDs), title: item.name, detail: detail(item), open: { sheet = .workout(task) }) {
                if DayRules.canChangePlan(item.day, today: app.today) { MoreMenu("Change plan") { PlanMenu(item: item) } }
            }
            if DayRules.canStart(item.day, today: app.today) { Button("Start") { app.start(item) }.buttonStyle(.wide) }
        }
    }

    private func finished(_ session: LoggedSession) -> some View {
        DayCard(exercises: exercises(session.exercises.map(\.exerciseID)), title: session.name, detail: detail(session), open: { sheet = .session(session.id) }) {}
    }

    private func rest(_ item: PlanItem) -> some View {
        HStack(spacing: 14) {
            Icon("moon", size: 22).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text("Rest day").type(22, .semibold, em: -0.01)
                if item.day >= app.today { Text("Counts toward your streak").type(14).foregroundStyle(Palette.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if DayRules.canChangePlan(item.day, today: app.today) { MoreMenu("Change plan") { PlanMenu(item: item) } }
        }
        .frame(minHeight: 72)
    }

    private func row(_ session: LoggedSession) -> some View {
        WorkoutRow(name: session.name, detail: detail(session), exercises: exercises(session.exercises.map(\.exerciseID)), open: { sheet = .session(session.id) }) {
            Icon("checkmark", size: 16).foregroundStyle(Palette.accent).frame(width: Metric.touch)
        }
    }

    private func row(_ item: PlanItem) -> some View {
        let task = WorkoutTask(item)
        return WorkoutRow(name: item.name, detail: Format.exercises(item.exerciseIDs.count), exercises: exercises(item.exerciseIDs), open: { sheet = .workout(task) }) {
            if DayRules.canStart(item.day, today: app.today) { RoundButton("play.fill", "Start \(item.name)") { app.start(item) } }
            if DayRules.canChangePlan(item.day, today: app.today) { MoreMenu("Change plan") { PlanMenu(item: item) } }
        }
    }

    private var goals: some View {
        Button { app.tab = .profile } label: {
            VStack(spacing: 14) {
                SectionLabel(String(localized: "This week's goals"))
                WeekGoalRings(goals: library.rewards.goals)
            }
        }
        .buttonStyle(.quiet)
    }

    // MARK: What to do on it

    /// The user's workouts: a tap shows one, its button starts it, or puts it on a day that is still to come.
    @ViewBuilder private var choices: some View {
        let isToday = day == app.today
        // A rest day and a workout cannot share a day.
        let canRest = library.canSetPlans([nil], on: day) && library.openPlans(on: day).isEmpty
        // One that is on this day is above already.
        let here = Set(library.openPlans(on: day).compactMap(\.workoutID)), others = library.workouts.filter { !here.contains($0.id) }
        VStack(spacing: 10) {
            if !library.workouts.isEmpty {
                HStack {
                    SectionLabel(!isToday ? String(localized: "Add to \(Format.weekday(day, today: app.today))")
                                 : here.isEmpty ? String(localized: "Your workouts") : String(localized: "Other workouts"))
                    Button { building = .new } label: { Icon("plus", size: 17).frame(width: Metric.touch, height: Metric.touch, alignment: .trailing) }
                        .buttonStyle(.quiet)
                        .accessibilityLabel(Text("New workout"))
                }
            }
            ForEach(others) { workout in
                YourWorkoutRow(workout: workout, name: workout.name, detail: library.status(of: workout) ?? Format.exercises(workout.exerciseIDs.count),
                          exercises: exercises(workout.exerciseIDs), day: day) { sheet = .workout(WorkoutTask(workout, day: day)) }
            }
            if canRest {
                Button { library.plan(nil, on: day) } label: {
                    HStack(spacing: 10) {
                        Icon("moon", size: 16).frame(width: 20)
                        Text(isToday ? "Take a rest day" : "Rest day").type(16, .medium)
                    }
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, minHeight: 54)
                }
                .buttonStyle(.quiet)
            }
        }
    }

    // MARK: Words

    private func exercises(_ ids: [String]) -> [Exercise] { ids.compactMap { app.catalog[$0] } }

    private func detail(_ session: LoggedSession) -> String {
        let sets = session.setCount == 1 ? String(localized: "1 set") : String(localized: "\(session.setCount) sets")
        return "\(Format.minutes(session.duration)) · \(sets)"
    }

    private func detail(_ item: PlanItem) -> String {
        let count = Format.exercises(item.exerciseIDs.count)
        if item.day < app.today { return String(localized: "\(count) · not completed") }
        guard let last = item.workoutID.flatMap(library.history.last(workoutID:)) else { return count }
        return String(localized: "\(count) · last time \(Format.minutes(last.duration))")
    }
}

/// One of the user's workouts below the day.
private struct YourWorkoutRow: View {
    let workout: Workout
    /// Copied, so a row on its way out does not read a deleted workout.
    let name: String
    let detail: String
    let exercises: [Exercise]
    let day: DayKey
    let open: () -> Void
    @State private var isDeleting = false
    @Environment(AppModel.self) private var app

    var body: some View {
        WorkoutRow(name: name, detail: detail, exercises: exercises, open: open) {
            if day == app.today {
                RoundButton("play.fill", "Start \(name)") { app.begin(workout) }
            } else {
                RoundButton("plus", "Add \(name)") { withAnimation(.snappy) { _ = app.library.plan(workout, on: day) } }
            }
        }
        .swipeToDelete("Delete workout", radius: WorkoutFace.rowRadius, isAsking: $isDeleting) { withAnimation(.snappy) { app.library.delete(workout) } }
    }
}

/// Moves a plan to one of the next days, or takes it off its day.
private struct PlanMenu: View {
    let item: PlanItem
    @Environment(AppModel.self) private var app

    var body: some View {
        if let workout = app.library.workout(item.workoutID) {
            Menu("Move to", systemImage: "calendar") {
                ForEach((0..<7).map { app.today.adding($0) }.filter { $0 != item.day }, id: \.self) { day in
                    Button(title(day)) {
                        withAnimation(.snappy) { _ = app.library.move(item, workout, to: day) }
                    }
                }
            }
        }
        Button("Remove", systemImage: "minus.circle") { withAnimation(.snappy) { _ = app.library.remove(item) } }
    }

    private func title(_ day: DayKey) -> String {
        app.today.days(until: day) < 2 ? Format.relativeDay(day, today: app.today) : Format.weekday(day, today: app.today)
    }
}

/// The body map with the workout's name and one line below it. A tap on any of it opens the workout.
private struct DayCard<Trailing: View>: View {
    let exercises: [Exercise]
    let title: String
    let detail: String
    let open: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 16) {
            Button(action: open) { BodyMap(exercises: exercises, height: BodyMap.card) }.buttonStyle(.quiet).accessibilityHidden(true)
            HStack(spacing: 8) {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(title).type(26, .semibold, em: -0.02).lineLimit(2)
                            Image(systemName: "chevron.right").type(14, .semibold).foregroundStyle(Palette.placeholder).accessibilityHidden(true)
                        }
                        Text(detail).type(15, digits: true).foregroundStyle(Palette.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.quiet)
                trailing
            }
        }
    }
}

/// A workout as a row: the muscles it works, its name and one line, and what can be done with it on the right.
struct WorkoutRow<Trailing: View>: View {
    let name: String
    let detail: String
    let exercises: [Exercise]
    let open: () -> Void
    @ViewBuilder var trailing: Trailing
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 14) {
                    // The largest text needs the whole width.
                    if app.media.bodyMap != nil, !textSize.isAccessibilitySize {
                        WorkoutFace.thumbnail(exercises).frame(width: 52, height: WorkoutFace.thumbnail).accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).type(17, .semibold).lineLimit(2)
                        Text(detail).type(13, digits: true).foregroundStyle(Palette.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 10)
            }
            .buttonStyle(.quiet)
            trailing
        }
        .padding(.leading, 14)
        .padding(.trailing, 14)
        .frame(minHeight: 84)
        .background(Palette.sheet, in: .rect(cornerRadius: WorkoutFace.rowRadius, style: .continuous))
    }
}

/// A small round button that does something right here.
struct RoundButton: View {
    let icon: String
    let label: LocalizedStringKey
    let action: () -> Void

    init(_ icon: String, _ label: LocalizedStringKey, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 14).frame(width: Metric.touch, height: Metric.touch).background(Palette.key, in: .circle)
        }
        .buttonStyle(.quiet(.press))
        .accessibilityLabel(Text(label))
    }
}

/// Two centered lines under the figure, with nothing on it lit, and a button at the bottom.
struct Message<Action: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey?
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
            BodyMap(exercises: [], height: map).accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title).type(26, .semibold, em: -0.02).lineLimit(2)
                if let detail { Text(detail).type(15, digits: true).foregroundStyle(Palette.secondary) }
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}
