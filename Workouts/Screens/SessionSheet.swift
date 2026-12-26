// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// What was done in one past workout. A tap on an exercise corrects its numbers, and the whole workout can be deleted.
struct SessionSheet: View {
    let id: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dismiss) private var dismiss
    @State private var isAsking = false
    @State private var isDeleted = false
    @State private var correcting: ExerciseHistoryView.Entry?

    private static let figure: CGFloat = 124

    var body: some View {
        ScrollView {
            if let session = app.library.history[id] {
                let bests = Dictionary(app.library.history.bests(in: session).map { ($0.exerciseID, $0.headline) }) { first, _ in first }
                VStack(alignment: .leading, spacing: 10) {
                    header(session)
                    ForEach(session.exercises.supersets(\.superset), id: \.first?.id) { group in
                        VStack(spacing: 0) {
                            ForEach(group) { exercise in
                                Button { correcting = .init(session: id, exercise: exercise.id) } label: {
                                    LoggedPart(exercise: exercise, name: app.catalog[exercise.exerciseID]?.name ?? exercise.exerciseID,
                                               best: bests[exercise.exerciseID]?.values, units: app.settings.units)
                                }
                                .buttonStyle(.quiet)
                                .accessibilityHint(Text("Edit the logged sets for this session"))
                                    .padding(.leading, group.count > 1 ? 14 : 0)
                                    .background {
                                        if group.count > 1 {
                                            let isFirst = exercise.id == group.first?.id, isLast = exercise.id == group.last?.id
                                            SupersetBar(isFirst: isFirst, isLast: isLast)
                                                .padding(.leading, 16).padding(.top, isFirst ? 17 : 0).padding(.bottom, isLast ? 17 : 0)
                                        }
                                    }
                            }
                        }
                        .background(Palette.control, in: .rect(cornerRadius: 22, style: .continuous))
                    }
                    if !session.heart.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Heart rate").type(16, .medium)
                            HeartRateView(session: session, size: 20)
                        }
                        .padding(18)
                        .background(Palette.control, in: .rect(cornerRadius: 22, style: .continuous))
                    }
                    deletion
                }
                .padding(.horizontal, Metric.margin)
                .padding(.bottom, 24)
            }
        }
        // The question is higher than the button it replaces, so its answers would be below the edge.
        .defaultScrollAnchor(isAsking ? .bottom : .top, for: .sizeChanges)
        .scrollIndicators(.hidden)
        .sheetStyle([.fraction(0.7), .large])
        .sheet(item: $correcting) { CorrectionSheet(session: $0.session, exercise: $0.exercise) }
        // Once the sheet is gone, so it does not empty while it closes.
        .onDisappear { if isDeleted { withAnimation(.snappy) { app.delete(session: id) } } }
    }

    @ViewBuilder private var deletion: some View {
        if isAsking {
            VStack(alignment: .leading, spacing: 14) {
                DeleteLoggedQuestion()
                KeepButtons(action: "Delete", look: .destructive) { isAsking = false } perform: {
                    isDeleted = true
                    dismiss()
                }
            }
            .padding(.top, 18)
        } else {
            Button { withAnimation(.snappy) { isAsking = true } } label: {
                Text("Delete workout").type(16, .medium).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(.quiet)
            .padding(.top, 8)
        }
    }

    private func header(_ session: LoggedSession) -> some View {
        let exercises = session.exercises.compactMap { app.catalog[$0.exerciseID] }
        let hasFigure = app.media.bodyMap != nil && !textSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 0) {
            Text(session.name).type(26, .semibold, em: -0.02).accessibilityAddTraits(.isHeader)
            Text(Format.longDay(session.day, today: app.today)).type(15).foregroundStyle(Palette.secondary).padding(.top, 4)
            Spacer(minLength: 20)
            HStack(alignment: .top, spacing: 10) {
                Stat(value: Format.clock(Int(session.duration)), label: String(localized: "time"), size: 22)
                Stat(value: session.setCount.formatted(), label: session.setCount == 1 ? String(localized: "set") : String(localized: "sets"), size: 22)
                Stat(value: Format.volume(Volume.kg(session), app.settings.units.weight),
                     label: String(localized: "\(app.settings.units.weight.rawValue) lifted"), size: 22)
            }
        }
        .padding(.vertical, 18)
        .padding(.trailing, hasFigure ? Self.figure : 0)
        .frame(minHeight: hasFigure ? 176 : nil)
        .background(alignment: .bottomTrailing) {
            // It stands on the first card.
            if hasFigure { BodyMap(exercises: exercises, height: 168, style: .oneSide).frame(width: Self.figure).padding(.bottom, -10) }
        }
    }
}

/// An exercise and the sets that were entered. A set that beat everything before it is orange.
private struct LoggedPart: View {
    let exercise: LoggedExercise
    let name: String
    let best: SetValues?
    let units: UnitPreference
    /// Three sets side by side, fewer when the text is large.
    @ScaledMetric(relativeTo: .title3) private var column: CGFloat = 84

    var body: some View {
        let bestSet = best.flatMap { best in exercise.workingSets.first { $0.values == best }?.id }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(name).type(16, .medium).frame(maxWidth: .infinity, alignment: .leading)
                if let caption { Text(caption).type(13).foregroundStyle(Palette.secondary) }
                Icon("chevron.right", size: 12).foregroundStyle(Palette.placeholder)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: column), spacing: 12, alignment: .topLeading)], alignment: .leading, spacing: 12) {
                ForEach(exercise.sets) { set(of: $0.values, isWarmUp: $0.isWarmUp, isBest: $0.id == bestSet) }
            }
        }
        .padding(18)
        // A grid is not combined, so the sets are spoken from here.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(exercise.sets.map { set in
            let text = Format.set(set.values, kind: exercise.kind, units: units)
            if set.isWarmUp { return "\(String(localized: "Warm-up")), \(text)" }
            return set.id == bestSet ? "\(text), \(String(localized: "New best"))" : text
        }.joined(separator: ", ")))
    }

    private func set(of values: SetValues, isWarmUp: Bool, isBest: Bool) -> some View {
        let distance = exercise.kind == .cardio ? Format.distance(values) : nil
        return VStack(alignment: .leading, spacing: 2) {
            Text(distance == nil ? Format.set(values, kind: exercise.kind, units: units) : Format.clock(values.seconds ?? 0))
                .type(20, .semibold, em: -0.01, digits: true).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(isBest ? Palette.accent : isWarmUp ? Palette.secondary : Palette.primary)
            if let distance { Text(distance).type(13, digits: true).foregroundStyle(isBest ? Palette.accent : Palette.secondary) }
            if isBest { Text("New best").type(13).foregroundStyle(Palette.accent) }
            if isWarmUp { Text("Warm-up").type(13).foregroundStyle(Palette.secondary) }
        }
    }

    /// What the numbers are, where they do not say it themselves.
    private var caption: String? {
        switch exercise.kind {
        case .weighted:
            let unit = units.weight.rawValue
            return exercise.implements > 1 ? String(localized: "\(unit) each") : unit
        case .bodyweight, .repsOnly: return exercise.isPerSide ? String(localized: "reps each side") : String(localized: "reps")
        case .hold, .cardio, .carry: return nil
        }
    }
}
