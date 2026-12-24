// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What the Coach tab says without a key. All of it is worked out on the phone.
struct Insight: Sendable, Equatable, Identifiable {
    enum Kind: Sendable, Equatable { case rising, volume, untrained }
    var kind: Kind
    var title: String
    /// The numbers it is about. Several are one exercise over time, the newest last.
    var figures: [String]
    /// The unit of a weight, which the figures leave out.
    var unit: String?
    /// Reads on from the figures.
    var caption: String
    var id: String { "\(kind) \(title)" }
}

enum Insights {
    static let limit = 5

    static func all(history: History, catalog: Catalog, today: DayKey, units: UnitPreference) -> [Insight] {
        Array((rising(history: history, catalog: catalog, units: units)
            + volumeChanges(history: history, catalog: catalog, today: today)
            + untrained(history: history, catalog: catalog, today: today)).prefix(limit))
    }

    /// Exercises whose headline rose in each of the last three sessions, which takes a fourth to rise from.
    static func rising(history: History, catalog: Catalog, units: UnitPreference) -> [Insight] {
        history.recentExerciseIDs.compactMap { id in
            let lines = history.headlines(for: id).suffix(4).map(\.headline)
            guard lines.count == 4, zip(lines, lines.dropFirst()).allSatisfy({ $1.score > $0.score + 1e-9 }),
                  let name = catalog[id]?.name else { return nil }
            let measure = lines[0].measure
            let figures = lines.suffix(3).map { line in
                switch measure {
                case .bestSet: Format.set(line.values, kind: .weighted, units: units)
                case .load: Format.set(line.values, kind: .bodyweight, units: units)
                case .reps: String(line.values.reps ?? 0)
                case .time, .distance: Format.headline(line)
                }
            }
            let caption = switch measure {
            case .bestSet, .load: String(localized: "best set, up 3 sessions in a row")
            case .reps: String(localized: "reps, up 3 sessions in a row")
            case .time: String(localized: "time, up 3 sessions in a row")
            case .distance: String(localized: "distance, up 3 sessions in a row")
            }
            return Insight(kind: .rising, title: name, figures: figures, unit: measure == .bestSet || measure == .load ? units.weight.rawValue : nil, caption: caption)
        }
    }

    /// The last seven days against the seven before, so a Monday is not compared with a whole week.
    static func volumeChanges(history: History, catalog: Catalog, today: DayKey) -> [Insight] {
        var now: [BodyRegion: Double] = [:], before: [BodyRegion: Double] = [:]
        for session in history.sessions {
            let age = session.day.days(until: today)
            guard (0..<14).contains(age) else { continue }
            for exercise in session.exercises {
                guard let part = catalog[exercise.exerciseID]?.bodyPart else { continue }
                let region = BodyRegion(bodyPart: part), kg = Volume.kg(exercise, bodyKg: session.bodyKg)
                if age < 7 { now[region, default: 0] += kg } else { before[region, default: 0] += kg }
            }
        }
        return BodyRegion.allCases.compactMap { region -> (Double, Insight)? in
            guard let old = before[region], old > 0, let new = now[region], new > 0 else { return nil }
            let change = (new - old) / old
            guard abs(change) >= 0.15 else { return nil }
            let caption = change > 0 ? String(localized: "more volume than last week") : String(localized: "less volume than last week")
            return (abs(change), Insight(kind: .volume, title: region.name, figures: ["\(Int((abs(change) * 100).rounded()))%"], caption: caption))
        }
        .sorted { $0.0 > $1.0 }.map(\.1)
    }

    /// Muscles trained in the last 60 days but not in the last 14, longest wait first.
    static func untrained(history: History, catalog: Catalog, today: DayKey) -> [Insight] {
        var last: [MuscleGroup: Int] = [:]
        for session in history.sessions {
            let age = session.day.days(until: today)
            guard (0...60).contains(age) else { continue }
            for exercise in session.exercises where !exercise.workingSets.isEmpty {
                for muscle in (catalog[exercise.exerciseID]?.primaryMuscles ?? []).compactMap(MuscleGroup.init(slug:)) {
                    last[muscle] = min(last[muscle] ?? age, age)
                }
            }
        }
        return last.filter { $0.value > 14 }
            .sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }
            .map { Insight(kind: .untrained, title: $0.key.name, figures: [String(localized: "\($0.value) days")], caption: String(localized: "since last trained")) }
    }
}
