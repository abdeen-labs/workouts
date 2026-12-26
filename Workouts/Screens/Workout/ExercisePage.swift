// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// One exercise: its name with everything that can be done to it, its rows, Add set.
struct ExercisePage: View {
    let exercise: SessionExercise
    let controller: WorkoutController
    let showInfo: () -> Void
    let swap: () -> Void

    private var engine: SessionEngine { controller.engine }

    var body: some View {
        let info = engine.info(exercise)
        let fields = info?.fields ?? [.reps, .weight]
        let grey = engine.placeholders(for: exercise)
        let rows = exercise.rows
        // What the main button is about.
        let open = rows.first { $0.clockStartedAt != nil }?.id ?? engine.openRow(of: exercise)?.id
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Button(action: showInfo) {
                            Text(info?.name ?? exercise.exerciseID).type(28, .semibold, em: -0.02)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: Metric.touch, alignment: .leading)
                        }
                        .buttonStyle(.quiet)
                        .accessibilityHint(Text("Shows how to do it"))
                        MoreMenu("Exercise options") { menu }
                    }
                    .padding(.horizontal, Metric.margin)

                    SetHeader(kind: exercise.kind, fields: fields, implements: exercise.implements, isPerSide: exercise.isPerSide, units: engine.units)
                        .padding(.top, 26).padding(.horizontal, Metric.margin)
                    let numbers = rows.numbers
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        SetRowView(number: numbers[index], name: rows.spokenNumber(index, exercise.kind), isNext: row.id == open, row: row, grey: index < grey.count ? grey[index] : SetValues(),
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

    @ViewBuilder private var menu: some View {
        Button("How to do it", systemImage: "info.circle", action: showInfo)
        if !exercise.wasSwappedOut { Button("Swap exercise", systemImage: "arrow.left.arrow.right", action: swap) }
        let rest = engine.restExercise.id == exercise.id ? engine.rest.length : engine.library.restLength(for: exercise.exerciseID)
        Picker("Rest \(Format.clock(rest))", systemImage: "timer", selection: Binding { rest } set: { engine.setRestLength($0, for: exercise) }) {
            ForEach(RestTimer.choices(with: rest), id: \.self) { Text(verbatim: Format.clock($0)) }
        }
        .pickerStyle(.menu)
        if engine.runningClock == nil { Button("Start rest", systemImage: "play") { withAnimation(.snappy) { engine.startRest() } } }
        if engine.exercises.count > 1 {
            Button("Remove", systemImage: "trash") { withAnimation(.snappy) { engine.remove(exercise) } }
        }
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
    enum Kind { case pair, single, many }
    let kind: Kind

    /// Number, then the fields with their separators, then what is on the right.
    static func kind(_ fields: [SetField], _ exercise: ExerciseKind) -> Kind {
        switch exercise {
        case .hold: fields.count == 1 ? .single : .many
        case .cardio: .many
        default: fields.count == 1 ? .single : .pair
        }
    }

    private func widths(_ total: CGFloat, _ count: Int) -> [CGFloat] {
        let rest = total - 28
        switch kind {
        case .pair: return [28, (rest - 24) / 2, 24, (rest - 24) / 2]
        case .single: return [28, rest - 28, 28]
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
            case .single:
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
    /// The one that is being done.
    var isNext = false

    var body: some View {
        Text(number?.formatted() ?? String(localized: "W", comment: "Short for warm-up, in place of a set's number"))
            .type(15, isNext ? .bold : .medium, digits: true).foregroundStyle(isNext ? Palette.accent : Palette.placeholder)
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
    let isNext: Bool
    let row: SetRow
    let grey: SetValues
    let exercise: SessionExercise
    let fields: [SetField]
    let controller: WorkoutController

    private var engine: SessionEngine { controller.engine }
    private var kind: SetColumns.Kind { SetColumns.kind(fields, exercise.kind) }

    var body: some View {
        SetColumns(kind: kind) {
            options
            switch kind {
            case .pair:
                cell(fields[0])
                Text(verbatim: "×").type(20).foregroundStyle(Palette.placeholder).frame(maxWidth: .infinity).accessibilityHidden(true)
                cell(fields[1])
            case .single:
                cell(fields[0])
                Color.clear.frame(width: 28, height: 1)
            case .many: ForEach(fields, id: \.self) { cell($0) }
            }
        }
        .padding(.vertical, 6)
        .background(Palette.background)
    }

    /// What can be done with the whole set, behind its number. It can be hit from the edge of the screen.
    private var options: some View {
        Menu {
            if exercise.kind != .cardio {
                Button(number == nil ? "Make it a set" : "Make it a warm-up", systemImage: number == nil ? "number" : "thermometer.medium") {
                    withAnimation(.snappy) { engine.toggleWarmUp(row: row.id, of: exercise) }
                }
            }
            if !row.values.isEmpty {
                Button("Clear", systemImage: "arrow.uturn.backward") {
                    controller.close()
                    withAnimation(.snappy) { engine.clear(row: row.id, of: exercise) }
                }
            }
            Button("Delete", systemImage: "trash") { withAnimation(.snappy) { controller.deleteRow(row.id, of: exercise) } }
        } label: {
            SetNumber(number: number, isNext: isNext).frame(width: 28, height: 60, alignment: .leading)
                .padding(.leading, 20).contentShape(.rect).padding(.leading, -20)
        }
        .buttonStyle(.quiet)
        .accessibilityLabel(Text(name))
        .accessibilityHint(Text("Set options"))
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
                .onTapGesture { controller.open(field, row: row.id, of: exercise) }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(Text("\(name), \(field.spoken)"))
                .accessibilityValue(spoken(entered, placeholder))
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
