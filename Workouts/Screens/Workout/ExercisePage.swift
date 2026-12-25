// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// One exercise: its name, its rows, Add set.
struct ExercisePage: View {
    let exercise: SessionExercise
    let controller: WorkoutController
    let showInfo: () -> Void

    private var engine: SessionEngine { controller.engine }

    var body: some View {
        let info = engine.info(exercise)
        let fields = info?.fields ?? [.reps, .weight]
        let grey = engine.placeholders(for: exercise)
        let rows = exercise.rows
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Button(action: showInfo) {
                        HStack(spacing: 12) {
                            Text(info?.name ?? exercise.exerciseID).type(28, .semibold, em: -0.02)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Icon("info.circle", size: 20).frame(width: 24).foregroundStyle(Palette.placeholder)
                        }
                        .frame(minHeight: Metric.touch)
                    }
                    .buttonStyle(.quiet)
                    .accessibilityHint(Text("Shows exercise instructions and alternatives"))
                    .padding(.horizontal, Metric.margin)

                    SetHeader(kind: exercise.kind, fields: fields, implements: exercise.implements, isPerSide: exercise.isPerSide, units: engine.units)
                        .padding(.top, 26).padding(.horizontal, Metric.margin)
                    let numbers = rows.numbers
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        SetRowView(number: numbers[index], name: rows.spokenNumber(index, exercise.kind), row: row, grey: index < grey.count ? grey[index] : SetValues(),
                                   exercise: exercise, fields: fields, controller: controller)
                            .swipeToDelete("Delete set") { withAnimation(.snappy) { controller.deleteRow(row.id, of: exercise) } }
                            .hairline()
                            .padding(.horizontal, Metric.margin)
                            .id(row.id)
                    }
                    if let note = lastTimeNote(rows) {
                        Text(note).type(14, digits: true).foregroundStyle(Palette.secondary)
                            .padding(.top, 14).padding(.horizontal, Metric.margin)
                    }
                    Button { withAnimation(.snappy) { engine.addRow(to: exercise) } } label: {
                        HStack(spacing: 8) {
                            Icon("plus", size: 13).frame(width: 18)
                            Text(exercise.kind == .cardio ? "Add segment" : "Add set").type(15, .medium)
                        }
                        .foregroundStyle(Palette.secondary)
                        .frame(minHeight: 52)
                    }
                    .buttonStyle(.quiet(.press))
                    .padding(.horizontal, Metric.margin)
                    if exercise.kind == .cardio, let running = rows.first(where: { $0.clockStartedAt != nil }) {
                        Button("Stop segment") { engine.stopClock(row: running.id, of: exercise) }
                            .buttonStyle(.wide(.active)).padding(.top, 20).padding(.horizontal, Metric.margin)
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .onChange(of: controller.target) { _, target in
                guard let target, target.exercise == exercise.id else { return }
                withAnimation(.snappy) { proxy.scrollTo(target.row, anchor: .center) }
            }
        }
        // A tap outside the fields puts the keypad away. Fields and buttons take their own taps first.
        .contentShape(.rect)
        .onTapGesture { controller.close() }
    }

    /// While a clock hides a hold's grey time, say what it was.
    private func lastTimeNote(_ rows: [SetRow]) -> String? {
        guard exercise.kind == .hold, let row = rows.first(where: { $0.clockStartedAt != nil }),
              let last = engine.lastValues(for: row, of: exercise)?.seconds else { return nil }
        return String(localized: "Last time \(Format.clock(last)) on this set")
    }
}

/// How wide the columns are. The header and the rows share it so they line up.
struct SetColumns: Layout {
    enum Kind { case pair, single, hold, many }
    let kind: Kind

    /// Number, then the fields with their separators, then what is on the right.
    static func kind(_ fields: [SetField], _ exercise: ExerciseKind) -> Kind {
        switch exercise {
        case .hold: fields.count == 1 ? .hold : .many
        case .cardio: .many
        default: fields.count == 1 ? .single : .pair
        }
    }

    private func widths(_ total: CGFloat, _ count: Int) -> [CGFloat] {
        let rest = total - 28
        switch kind {
        case .pair: return [28, (rest - 24) / 2, 24, (rest - 24) / 2]
        case .single: return [28, rest - 28, 28]
        case .hold: return [28, rest - 96, 96]
        case .many: return [28] + Array(repeating: rest / CGFloat(count - 1), count: count - 1)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 342
        let heights = zip(subviews, widths(width, subviews.count)).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, width) in zip(subviews, widths(bounds.width, subviews.count)) {
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }
}

struct SetHeader: View {
    let kind: ExerciseKind
    let fields: [SetField]
    let implements: Int
    let isPerSide: Bool
    let units: UnitPreference

    var body: some View {
        let columns = SetColumns.kind(fields, kind)
        SetColumns(kind: columns) {
            label(kind == .cardio ? String(localized: "Seg") : String(localized: "Set"), .leading)
            switch columns {
            case .pair:
                label(title(fields[0]))
                label("")
                label(title(fields[1]))
            case .single, .hold:
                label(title(fields[0]))
                label("")
            case .many: ForEach(fields, id: \.self) { label(title($0)) }
            }
        }
        .padding(.bottom, 6)
        .hairline()
        .accessibilityHidden(true)
    }

    private func label(_ text: String, _ alignment: Alignment = .center) -> some View {
        Text(text).textCase(.uppercase).type(11, .semibold, em: 0.08).foregroundStyle(Palette.secondary)
            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: alignment)
    }

    private func title(_ field: SetField) -> String {
        let weight = units.weight.rawValue
        switch field {
        case .weight:
            if kind == .bodyweight { return String(localized: "Added \(weight)") }
            return implements > 1 ? String(localized: "\(weight) each") : weight
        case .reps: return isPerSide ? String(localized: "Reps each side") : String(localized: "Reps")
        case .time: return isPerSide ? String(localized: "Time each side") : String(localized: "Time")
        case .distance: return Format.unit(kind == .carry ? units.distance.short : units.distance)
        case .incline: return String(localized: "Incl %")
        case .speed: return units.distance == .mi ? String(localized: "mph") : String(localized: "km/h")
        case .level: return String(localized: "Level")
        }
    }
}

/// The number of a set, or W for a warm-up.
struct SetNumber: View {
    let number: Int?

    var body: some View {
        Text(number?.formatted() ?? String(localized: "W", comment: "Short for warm-up, in place of a set's number"))
            .type(15, .medium, digits: true).foregroundStyle(Palette.placeholder)
    }
}

extension [SetRow] {
    /// "Set 2", "Segment 1" or "Warm-up".
    func spokenNumber(_ i: Int, _ kind: ExerciseKind) -> String {
        guard let number = numbers[i] else { return String(localized: "Warm-up") }
        return kind == .cardio ? String(localized: "Segment \(number)") : String(localized: "Set \(number)")
    }
}

private struct SetRowView: View {
    /// Nil for a warm-up.
    let number: Int?
    let name: String
    let row: SetRow
    let grey: SetValues
    let exercise: SessionExercise
    let fields: [SetField]
    let controller: WorkoutController

    private var engine: SessionEngine { controller.engine }
    private var kind: SetColumns.Kind { SetColumns.kind(fields, exercise.kind) }

    var body: some View {
        SetColumns(kind: kind) {
            if exercise.kind == .cardio { SetNumber(number: number).accessibilityHidden(true) } else { warmUp }
            switch kind {
            case .pair:
                cell(fields[0])
                Text(verbatim: "×").type(20).foregroundStyle(Palette.placeholder).frame(maxWidth: .infinity).accessibilityHidden(true)
                cell(fields[1])
            case .single:
                cell(fields[0])
                Color.clear.frame(width: 28, height: 1)
            case .hold:
                cell(fields[0])
                if row.clockStartedAt != nil { stop } else { Color.clear.frame(width: 96, height: 1) }
            case .many: ForEach(fields, id: \.self) { cell($0) }
            }
        }
        .padding(.vertical, 6)
        .background(Palette.background)
    }

    /// A tap on the number makes a warm-up of the set, and back. It can be hit from the edge of the screen.
    private var warmUp: some View {
        Button { withAnimation(.snappy) { engine.toggleWarmUp(row: row.id, of: exercise) } } label: {
            SetNumber(number: number).frame(width: 28, height: 60, alignment: .leading)
                .padding(.leading, 20).contentShape(.rect).padding(.leading, -20)
        }
        .buttonStyle(.quiet(.press))
        .accessibilityLabel(Text(name))
        .accessibilityHint(number == nil ? Text("Makes it a set") : Text("Makes it a warm-up"))
    }

    private var stop: some View {
        Button { engine.stopClock(row: row.id, of: exercise) } label: {
            Text("Stop").type(15, .semibold).foregroundStyle(Palette.background)
                .frame(width: 96, height: Metric.touch).background(Palette.accent, in: .capsule)
        }
        .buttonStyle(.quiet)
    }

    @ViewBuilder private func cell(_ field: SetField) -> some View {
        let target = WorkoutController.Target(exercise: exercise.id, row: row.id, field: field)
        let isOpen = controller.target == target
        if field == .time, let started = row.clockStartedAt {
            TimelineView(.periodic(from: started, by: 1)) { context in
                number(Format.clock(Int(engine.library.now().timeIntervalSince(started))), Palette.accent, .semibold)
            }
            .contentShape(.rect)
            .onTapGesture { engine.stopClock(row: row.id, of: exercise) }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text("Stop timer"))
        } else {
            let entered = Format.entered(field, row.values, kind: exercise.kind)
            let placeholder = Format.field(field, grey, kind: exercise.kind)
            let text = isOpen ? controller.keypad?.display ?? "" : entered ?? placeholder ?? ""
            // With only its reps in, a bodyweight set reads BW, but the weight in the keypad is still a suggestion.
            let isGrey = isOpen ? controller.keypad?.isFresh == true && row.values.number(field) == nil : entered == nil
            number(text.isEmpty ? (isOpen ? " " : "–") : text, isGrey || text.isEmpty ? Palette.placeholder : Palette.primary, isGrey ? .medium : .semibold)
                .background {
                    if isOpen {
                        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.sheet)
                            .strokeBorder(Palette.accent, lineWidth: 2)
                    }
                }
                .contentShape(.rect)
                .onTapGesture { tap(field, hasValue: entered != nil) }
                .onLongPressGesture { controller.open(field, row: row.id, of: exercise) }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(Text("\(name), \(field.spoken)"))
                .accessibilityValue(spoken(entered, placeholder))
                .accessibilityAction(named: Text("Enter a value")) { controller.open(field, row: row.id, of: exercise) }
        }
    }

    /// A time that is not there yet is measured. Everything else is typed.
    private func tap(_ field: SetField, hasValue: Bool) {
        if field == .time, !hasValue, controller.target == nil {
            controller.close()
            engine.startClock(row: row.id, of: exercise)
        } else {
            controller.open(field, row: row.id, of: exercise)
        }
    }

    private func spoken(_ entered: String?, _ placeholder: String?) -> Text {
        if let entered { return Text(entered) }
        if let placeholder { return Text("Not entered, suggested \(placeholder)") }
        return Text("Not entered")
    }

    private func number(_ text: String, _ color: Color, _ weight: Font.Weight) -> some View {
        Text(text).type(kind == .many ? 24 : 38, weight, em: -0.02, digits: true)
            .foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, minHeight: 60)
    }
}

extension Format {
    /// An entered number as a row shows it. A bodyweight set's untouched weight reads BW once its reps are in.
    static func entered(_ field: SetField, _ values: SetValues, kind: ExerciseKind) -> String? {
        if kind == .bodyweight, field == .weight {
            return values.weight == nil && values.reps == nil ? nil : self.field(.weight, values, kind: kind)
        }
        return self.field(field, values, kind: kind)
    }
}

extension SetField {
    var spoken: String {
        switch self {
        case .weight: String(localized: "Weight")
        case .reps: String(localized: "Reps")
        case .time: String(localized: "Time")
        case .distance: String(localized: "Distance")
        case .incline: String(localized: "Incline")
        case .speed: String(localized: "Speed")
        case .level: String(localized: "Level")
        }
    }
}
