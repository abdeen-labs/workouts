// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The sets of one exercise in a past workout. A number that was entered can get another value. Nothing can be
/// added, emptied or removed, because the day is over.
struct CorrectionSheet: View {
    let session: UUID
    let exercise: UUID
    @Environment(AppModel.self) private var app
    @State private var target: Target?
    @State private var pad: Keypad?

    private struct Target: Equatable { let row: UUID; let field: SetField }

    private var logged: LoggedExercise? { app.library.history[session]?.exercises.first { $0.id == exercise } }

    var body: some View {
        VStack(spacing: 0) {
            if let logged, let day = app.library.history[session]?.day {
                let fields = fields(of: logged)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(app.catalog[logged.exerciseID]?.name ?? logged.exerciseID).type(22, .semibold, em: -0.01)
                            .padding(.top, 18).accessibilityAddTraits(.isHeader)
                        Text(Format.longDay(day, today: app.today)).type(15, digits: true).foregroundStyle(Palette.secondary).padding(.top, 4)
                        SetHeader(kind: logged.kind, fields: fields, implements: logged.implements, isPerSide: logged.isPerSide, units: units(of: logged))
                            .padding(.top, 22)
                        let numbers = logged.sets.numbers
                        ForEach(Array(logged.sets.enumerated()), id: \.element.id) { i, row in
                            rowView(numbers[i], row, logged, fields)
                        }
                        Text("Tap a number to edit it.").type(14).foregroundStyle(Palette.secondary).padding(.top, 14)
                    }
                    .padding(.horizontal, Metric.margin)
                    .padding(.bottom, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
                if pad != nil {
                    KeypadTray(pad: pad, hint: hint(logged), action: "Done") { change in
                        if var now = pad { change(&now); pad = now }
                    } next: { save() }
                    .hairline(.top)
                    .transition(.move(edge: .bottom))
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(.snappy(duration: 0.22), value: pad == nil)
        .haptic(on: target) { $1 == nil ? nil : .key }
        .haptic(.log, on: logged)
        .sheetStyle([.large])
    }

    private func rowView(_ number: Int?, _ row: SetRow, _ logged: LoggedExercise, _ fields: [SetField]) -> some View {
        let columns = SetColumns.kind(fields, logged.kind)
        return SetColumns(kind: columns) {
            SetNumber(number: number)
                .accessibilityLabel(Text(logged.sets.firstIndex { $0.id == row.id }.map { logged.sets.spokenNumber($0, logged.kind) } ?? ""))
            switch columns {
            case .pair:
                cell(fields[0], row, logged, 38)
                Text(verbatim: "×").type(20).foregroundStyle(Palette.placeholder).frame(maxWidth: .infinity).accessibilityHidden(true)
                cell(fields[1], row, logged, 38)
            case .single, .hold:
                cell(fields[0], row, logged, 38)
                Color.clear.frame(width: 28, height: 1)
            case .many: ForEach(fields, id: \.self) { cell($0, row, logged, 24) }
            }
        }
        .padding(.vertical, 6)
        .hairline()
    }

    @ViewBuilder private func cell(_ field: SetField, _ row: SetRow, _ logged: LoggedExercise, _ size: CGFloat) -> some View {
        let isOpen = target == Target(row: row.id, field: field)
        // An untouched field was never the user's, so there is nothing to correct.
        let canCorrect = row.values.number(field) != nil
        let text = isOpen ? pad?.display ?? "" : Format.field(field, row.values, kind: logged.kind) ?? "–"
        Button { open(field, row, logged) } label: {
            Text(text.isEmpty ? " " : text).type(size, .semibold, em: -0.02, digits: true)
                .foregroundStyle(canCorrect ? Palette.primary : Palette.placeholder)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background {
                    if isOpen {
                        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.background)
                            .strokeBorder(Palette.accent, lineWidth: 2)
                    }
                }
        }
        .buttonStyle(.quiet)
        .disabled(!canCorrect)
        .accessibilityLabel(Text(field.spoken))
        .accessibilityValue(Text(text))
    }

    private func open(_ field: SetField, _ row: SetRow, _ logged: LoggedExercise) {
        save()
        target = Target(row: row.id, field: field)
        pad = Keypad(field: field, loaded: row.values.number(field), weightUnit: row.values.weightUnit ?? .lb,
                     allowsNegative: logged.kind == .bodyweight)
    }

    /// Writes what was typed. A value that would undo the set, such as no reps, is not taken.
    private func save() {
        if let target, let pad, pad.wasTyped, let value = pad.value {
            app.correct(session: session, exercise: exercise, row: target.row, [target.field: value])
        }
        target = nil
        pad = nil
    }

    /// "Set 2 · was 60 × 9"
    private func hint(_ logged: LoggedExercise) -> String {
        guard let i = logged.sets.firstIndex(where: { $0.id == target?.row }) else { return "" }
        let was = Format.set(logged.sets[i].values, kind: logged.kind, units: app.settings.units)
        return String(localized: "\(logged.sets.spokenNumber(i, logged.kind)) · was \(was)")
    }

    private func fields(of logged: LoggedExercise) -> [SetField] {
        app.catalog[logged.exerciseID]?.fields(as: logged.kind) ?? [.weight, .reps]
    }

    /// The header names the units the numbers were entered in, not the ones now in use.
    private func units(of logged: LoggedExercise) -> UnitPreference {
        var units = app.settings.units
        if let weight = logged.sets.lazy.compactMap(\.values.weightUnit).first { units.weight = weight }
        if let distance = logged.sets.lazy.compactMap(\.values.distanceUnit).first {
            units.distance = distance == .ft ? .mi : distance == .m ? .km : distance
        }
        return units
    }
}
