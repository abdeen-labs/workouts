// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// What the Coach did for a question, each thing as a card with the way back. What it may only do after a tap asks here.
struct ChangeCards: View {
    let changes: [CoachChange]
    let chat: UUID

    var body: some View {
        let shown = Shown.all(changes)
        // One workout is shown in full, several of them as an overview.
        let isCompact = shown.count { if case .created = $0.change.kind { $0.change.state == .done } else { false } } > 1
        VStack(alignment: .leading, spacing: 10) {
            ForEach(shown) { ChangeCard(change: $0.change, plan: $0.plan, chat: chat, isCompact: isCompact) }
        }
    }

    struct Shown: Identifiable, Equatable {
        let change: CoachChange
        /// The plan that goes when the new workout goes.
        var plan: CoachChange?
        var id: UUID { change.id }

        /// A new workout says on its card when it is planned. So a plan that only puts new ones on empty days has no card.
        static func all(_ changes: [CoachChange]) -> [Shown] {
            let new = Set(changes.compactMap { if case .created(let id, _) = $0.kind { id } else { nil } })
            func planned(_ change: CoachChange) -> [UUID?]? {
                guard case .planned(let days) = change.kind, days.allSatisfy({ $0.before.isEmpty && !$0.after.isEmpty }) else { return nil }
                let ids = days.flatMap { $0.after.map(\.workoutID) }
                return ids.allSatisfy { $0.map(new.contains) == true } && Set(ids).count == ids.count ? ids : nil
            }
            return changes.filter { planned($0) == nil }.map { change in
                guard case .created(let id, _) = change.kind else { return Shown(change: change) }
                return Shown(change: change, plan: changes.first { planned($0) == [id] })
            }
        }
    }
}

private struct ChangeCard: View {
    let change: CoachChange
    let plan: CoachChange?
    let chat: UUID
    let isCompact: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var editing: BuilderTask?

    var body: some View {
        Group {
            switch change.state {
            case .undone: over(String(localized: "Undone"))
            case .declined: over(String(localized: "Kept"))
            case .asking, .done: card
            }
        }
        .fullScreenCover(item: $editing) { BuilderView(workout: $0.workout) { _ in } }
    }

    @ViewBuilder private var card: some View {
        switch change.kind {
        case .created(let id, let list):
            face(id, list, lines: WorkoutFace.Line.all(list.exercises, name), status: status(id), isCompact: isCompact)
            footer(String(localized: "New workout"))
        case .changed(let id, let before, let after):
            let isNamed = before.name != after.name, isSorted = !isNamed && Set(before.exerciseIDs) == Set(after.exerciseIDs)
            face(id, after, lines: ChangeWords.lines(before, after, name),
                 status: isNamed ? String(localized: "Renamed from \(before.name)") : isSorted ? String(localized: "New order") : status(id))
            footer(String(localized: "Changed"))
        case .deleted(let id, let list):
            if change.state == .asking {
                face(id, list, lines: WorkoutFace.Line.all(list.exercises, name), status: status(id), isCompact: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Delete \(list.name)?").type(17, .semibold)
                    Text("Planned days go too. Past workouts stay.").type(14).foregroundStyle(Palette.secondary)
                }
                .padding(.top, 4)
                .accessibilityElement(children: .combine)
                buttons("Delete", .destructive)
            } else {
                over(String(localized: "Deleted"))
            }
        case .exercise(let exercise):
            plain {
                VStack(alignment: .leading, spacing: 3) {
                    Text(exercise.name).type(16, .medium)
                    Text(Exercise(exercise).summaryWithEquipment).type(13).foregroundStyle(Palette.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            footer(String(localized: "New exercise"))
        case .planned(let days):
            plain { DayList(days: days) }
            footer(days.contains { !$0.before.isEmpty } ? String(localized: "Plan changed") : String(localized: "Planned"))
        case .rest(let id, let before, let after):
            plain { NewNumber(title: name(id), detail: String(localized: "Rest"), before: Format.clock(before), after: Format.clock(after)) }
            footer(String(localized: "Changed"))
        case .erased(let done):
            if change.state == .done || app.library.history[done.session] == nil {
                over(String(localized: "Deleted"))
            } else {
                plain {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(done.name).type(16, .medium)
                        Text(verbatim: "\(Format.shortDay(done.day, today: app.today)) · \(Format.minutes(done.duration))")
                            .type(13, digits: true).foregroundStyle(Palette.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                DeleteLoggedQuestion().padding(.top, 4)
                buttons("Delete", .destructive)
            }
        case .corrected(let wrong) where change.state == .asking && app.library.history[wrong.session] == nil:
            over(String(localized: "Deleted"))
        case .corrected(let wrong):
            let units = app.settings.units
            plain {
                NewNumber(title: name(wrong.exerciseID), detail: String(localized: "Set \(wrong.set) · \(Format.shortDay(wrong.day, today: app.today))"),
                          before: ChangeWords.set(wrong.before, wrong, units), after: ChangeWords.set(wrong.after, wrong, units))
            }
            if change.state == .asking { buttons("Change", .filled) } else { footer(String(localized: "Changed")) }
        }
    }

    // MARK: Pieces

    private func face(_ id: UUID, _ list: CoachChange.List, lines: [WorkoutFace.Line], status: String?, isCompact: Bool = false) -> some View {
        let workout = app.library.workout(id)
        return Button { editing = workout.map(BuilderTask.edit) } label: {
            WorkoutFace(name: list.name, status: status, exercises: list.exerciseIDs.compactMap { app.catalog[$0] }, isCompact: isCompact,
                        lines: lines, most: 10, fill: Palette.sheet)
                // Or it takes the empty space below the last answer.
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.quiet)
        .disabled(workout == nil)
    }

    private func plain(@ViewBuilder _ content: () -> some View) -> some View {
        content().padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.sheet, in: .rect(cornerRadius: WorkoutFace.radius, style: .continuous))
    }

    /// What was done, and the way back while there is one.
    private func footer(_ text: String) -> some View {
        HStack(spacing: 12) {
            Text(text).type(13).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
            if app.coach.canUndo(change) {
                Button { withAnimation(.snappy) { undo() } } label: {
                    Text("Undo").type(15, .semibold).frame(minWidth: Metric.touch, minHeight: Metric.touch, alignment: .trailing)
                }
                .buttonStyle(.quiet(.press))
                .accessibilityLabel(Text("Undo: \(title)"))
            }
        }
        .frame(minHeight: Metric.touch)
        .padding(.horizontal, 4)
        .padding(.top, -10)
    }

    /// The plan first, because it needs the workout.
    private func undo() {
        for change in [plan, change].compactMap({ $0 }) where app.coach.canUndo(change) { app.coach.undo(change, in: chat) }
    }

    private func buttons(_ action: LocalizedStringKey, _ look: WideButton.Look) -> some View {
        KeepButtons(action: action, look: look) { app.coach.decline(change, in: chat) } perform: { app.coach.confirm(change, in: chat) }
            .padding(.bottom, 6)
    }

    /// What is settled and has nothing left to show.
    private func over(_ text: String) -> some View {
        Text(verbatim: "\(title) · \(text)").type(14, digits: true).foregroundStyle(Palette.secondary).padding(.vertical, 4)
    }

    private var title: String {
        switch change.kind {
        case .created(_, let list), .changed(_, _, let list), .deleted(_, let list): list.name
        case .exercise(let exercise): exercise.name
        case .planned(let days): days.count == 1 ? Format.shortDay(days[0].day, today: app.today) : String(localized: "\(days.count) days planned")
        case .rest(let id, _, _): name(id)
        case .corrected(let wrong): name(wrong.exerciseID)
        case .erased(let done): done.name
        }
    }

    private func name(_ id: String) -> String { app.catalog[id]?.name ?? id }
    private func status(_ id: UUID) -> String? { app.library.workout(id).flatMap(app.library.status) }
}

/// Before a workout is deleted from the log.
struct DeleteLoggedQuestion: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Delete this workout?").type(17, .semibold)
            Text(app.settings.healthIsOn ? "This can't be undone. It will be deleted from Apple Health too." : "This can't be undone.")
                .type(14).foregroundStyle(Palette.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The two answers to a question about something that cannot be brought back.
struct KeepButtons: View {
    let action: LocalizedStringKey
    let look: WideButton.Look
    let keep: () -> Void
    let perform: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let side = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        side {
            Button("Keep") { withAnimation(.snappy, keep) }.buttonStyle(.wide(.outline))
            Button(action) { withAnimation(.snappy, perform) }.buttonStyle(.wide(look))
        }
    }
}

/// The days a plan covers, with what each has now.
private struct DayList: View {
    let days: [CoachChange.Day]
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Eight lines at most: the last one counts what did not fit.
        let shown = Array(days.prefix(days.count > 8 ? 7 : 8))
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(shown, id: \.day) { day in VStack(alignment: .leading, spacing: 2) { date(day); names(day) } }
                more(shown.count)
            }
        } else {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 10) {
                ForEach(shown, id: \.day) { day in GridRow { date(day); names(day) }.accessibilityElement(children: .combine) }
                more(shown.count)
            }
        }
    }

    private func date(_ day: CoachChange.Day) -> some View { Text(Format.shortDay(day.day, today: app.today)).type(14, digits: true).foregroundStyle(Palette.secondary) }

    private func names(_ day: CoachChange.Day) -> some View {
        Text(ChangeWords.names(day)).type(16, .medium).foregroundStyle(day.after.contains { $0.workoutID != nil } ? Palette.primary : Palette.secondary)
    }

    @ViewBuilder private func more(_ shown: Int) -> some View {
        if days.count > shown { Text("\(days.count - shown) more").type(14).foregroundStyle(Palette.secondary) }
    }
}

/// A number that takes the place of another. Next to its name, or below it when there is no room.
private struct NewNumber: View {
    let title: String, detail: String, before: String, after: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                words
                Spacer(minLength: 0)
                numbers(.trailing)
            }
            VStack(alignment: .leading, spacing: 12) { words; numbers(.leading) }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("\(title), \(detail), \(before) to \(after)"))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).type(16, .medium)
            Text(detail).type(13, digits: true).foregroundStyle(Palette.secondary)
        }
        .multilineTextAlignment(.leading)
    }

    private func numbers(_ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 1) {
            Text(before).type(14, digits: true).strikethrough().foregroundStyle(Palette.placeholder)
            Text(after).type(24, .semibold, em: -0.02, digits: true)
        }
    }
}

/// How a change is told.
enum ChangeWords {
    /// What the workout has now, the new ones marked, and then what it no longer has.
    static func lines(_ before: CoachChange.List, _ after: CoachChange.List, _ name: (String) -> String) -> [WorkoutFace.Line] {
        // What is in one list more often than in the other.
        var left = before.exerciseIDs
        let now = zip(after.exerciseIDs, WorkoutFace.Line.all(after.exercises, name)).map { id, line in
            var line = line
            if let i = left.firstIndex(of: id) { left.remove(at: i) } else { line.look = .added }
            return line
        }
        return now + left.map { WorkoutFace.Line(name: name($0), look: .removed) }
    }

    static func names(_ day: CoachChange.Day) -> String {
        day.after.isEmpty ? String(localized: "Nothing planned")
            : day.after.map { $0.workoutID == nil ? String(localized: "Rest day") : $0.name }.formatted(.list(type: .and, width: .narrow))
    }

    /// Incline, speed and level are not part of how a set is written, so they are named.
    static func set(_ values: SetValues, _ wrong: CoachChange.Correction, _ units: UnitPreference) -> String {
        func text(_ field: SetField) -> String? { wrong.numbers[field] == nil ? nil : Format.field(field, values, kind: wrong.kind) }
        let named = [text(.incline).map { String(localized: "incline \($0)") }, text(.speed).map { String(localized: "speed \($0)") },
                     text(.level).map { String(localized: "level \($0)") }].compactMap { $0 }
        return ((named.count < wrong.numbers.count ? [Format.set(values, kind: wrong.kind, units: units)] : []) + named).joined(separator: ", ")
    }
}
