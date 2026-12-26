// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// One exercise over time: its best, a line, and what was done lately.
struct ExerciseHistoryView: View {
    let exerciseID: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var correcting: Entry?
    @State private var shown: Exercise?

    struct Entry: Identifiable {
        let session: UUID
        let exercise: UUID
        var id: UUID { exercise }
    }

    private static let charted = 24
    private static let listed = 12

    var body: some View {
        let history = app.library.history, units = app.settings.units
        let entries = history.entries(for: exerciseID)
        let headlines = history.headlines(for: exerciseID)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton { dismiss() }
                HStack(spacing: 4) {
                    Text(app.catalog[exerciseID]?.name ?? exerciseID).type(28, .semibold, em: -0.02)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    if let exercise = app.catalog[exerciseID], exercise.hasForm {
                        Button { shown = exercise } label: {
                            Icon("info.circle", size: 20).foregroundStyle(Palette.secondary).frame(width: Metric.touch, height: Metric.touch, alignment: .trailing)
                        }
                        .buttonStyle(.quiet)
                        .accessibilityLabel(Text("How to do it"))
                    }
                }
                .padding(.top, 4)
                HStack(alignment: .top, spacing: 12) {
                    if let best = history.best(for: exerciseID) {
                        let implements = entries.last?.exercise.implements ?? 1, unit = units.weight.rawValue
                        Stat(value: best.value, label: label(best, implements: implements),
                             note: history.bestDay(for: exerciseID).map { Format.dayAndMonth($0, today: app.today) })
                        if best.measure == .bestSet {
                            Stat(value: Format.grouped(units.weight.fromKg(best.score).rounded()),
                                 label: implements > 1 ? String(localized: "est. 1RM, \(unit) each") : String(localized: "est. 1RM, \(unit)"))
                        }
                    }
                    let count = Set(entries.map(\.session.id)).count
                    Stat(value: count.formatted(), label: count == 1 ? String(localized: "session") : String(localized: "sessions"))
                }
                .padding(.top, 22)
                // One session is a number, not a line.
                if headlines.count > 1, let measure = headlines.last?.headline.measure {
                    let isGuess = measure == .load && history.bodyKg == nil
                    SectionLabel(isGuess ? String(localized: "Added weight and reps") : title(measure)).padding(.top, 26).padding(.bottom, 4)
                    TrendChart(points: Array(headlines.suffix(Self.charted)), units: units, showsScale: !isGuess).padding(.top, 8)
                }
                // Those of its kind of lift that it counts for: a bench dip adds to the reps of all dips, but not to the most in one set.
                if let exercise = app.catalog[exerciseID], let lift = Lift(exercise) {
                    let standings = app.library.rewards.standings(for: .lift(lift), units: units).filter { lift.counts($0.track.goal, of: exercise) }
                    if !standings.isEmpty {
                        SectionLabel(String(localized: "Trophies · \(lift.name)")).padding(.top, 22).padding(.bottom, 4)
                        ForEach(standings) { StandingRow(standing: $0, title: $0.track.title) }
                    }
                }
                SectionLabel(String(localized: "Recent")).padding(.top, 22).padding(.bottom, 4)
                ForEach(Array(entries.suffix(Self.listed).reversed()), id: \.exercise.id) { entry in
                    Button { correcting = Entry(session: entry.session.id, exercise: entry.exercise.id) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(Format.shortDay(entry.session.day, today: app.today)).foregroundStyle(Palette.secondary)
                                .fixedSize()
                            Text(entry.exercise.workingSets.map { Format.set($0.values, kind: entry.exercise.kind, units: units).joinedByHardSpaces }.joined(separator: " · "))
                                .fontWeight(.medium)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .type(15, digits: true)
                        .padding(.vertical, 8)
                        .frame(minHeight: 52)
                        .hairline()
                    }
                    .buttonStyle(.quiet)
                    .accessibilityHint(Text("Edit the logged sets for this session"))
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .toolbarVisibility(.hidden, for: .navigationBar)
        .sheet(item: $shown) { FormSheet(exercise: $0) }
        .sheet(item: $correcting) { CorrectionSheet(session: $0.session, exercise: $0.exercise) }
    }

    private func title(_ measure: Headline.Measure) -> String {
        switch measure {
        case .bestSet: String(localized: "Estimated 1RM")
        case .load: String(localized: "Estimated 1RM with your body weight")
        case .reps: String(localized: "Most reps per session")
        case .time: String(localized: "Longest time per session")
        case .distance: String(localized: "Farthest per session")
        }
    }

    private func label(_ best: Headline, implements: Int) -> String {
        switch best.measure {
        case .reps: return String(localized: "most reps")
        case .load where (best.values.weight ?? 0) == 0: return String(localized: "most reps")
        case .bestSet, .load:
            let unit = (best.values.weightUnit ?? .kg).rawValue
            return implements > 1 ? String(localized: "best set, \(unit) each") : String(localized: "best set, \(unit)")
        case .time: return String(localized: "longest time")
        case .distance: return String(localized: "farthest")
        }
    }
}

extension Headline {
    /// The number without what its caption already says: "10 × 60", "5 × +25", "9", "1:00", "1.10 mi".
    var value: String {
        switch measure {
        case .bestSet: "\(values.reps ?? 0) × \(Format.plain(values.weight ?? 0))"
        case .load where (values.weight ?? 0) != 0: "\(values.reps ?? 0) × \(Format.field(.weight, values, kind: .bodyweight) ?? "")"
        case .reps, .load: "\(values.reps ?? 0)"
        case .time, .distance: Format.headline(self)
        }
    }
}

extension String {
    /// Keeps "10 × 60" on one line when a list of sets wraps.
    var joinedByHardSpaces: String { replacingOccurrences(of: " ", with: "\u{00A0}") }
}

/// The artboards' plain chevron.
struct BackButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Icon("chevron.left", size: 15).frame(width: Metric.touch, height: Metric.touch).foregroundStyle(Palette.secondary)
        }
        .buttonStyle(.quiet)
        .padding(.leading, -13)
        .accessibilityLabel(Text("Back"))
    }
}
