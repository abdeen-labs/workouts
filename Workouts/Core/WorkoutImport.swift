// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import CoreGraphics
import Foundation

/// A workout read from a list, for the user to check before it is saved.
struct WorkoutDraft: Sendable, Equatable {
    var name: String
    var exercises: ExerciseList
    /// What was on the list and is not in the catalog, as it was written.
    var missing: [String] = []
}

/// What a model says is on the list.
struct WorkoutReply: Sendable, Equatable {
    struct Line: Sendable, Equatable {
        var written: String
        /// The catalog's name for it. Empty when it has none.
        var match: String
        /// The same for neighbors that are done in turns. Empty for all others.
        var superset = ""
    }
    var name: String
    var lines: [Line]
}

/// Turns a list into workouts: what the model is given, and what becomes of its answer.
enum WorkoutImport {
    enum Problem: LocalizedError, Equatable {
        case noText, noExercises

        var errorDescription: String? {
            switch self {
            case .noText: String(localized: "No text found in this picture.")
            case .noExercises: String(localized: "No exercises found.")
            }
        }
    }

    /// Every exercise there is, then what the user gave.
    static func request(typed: String, pictures: [String], catalog: Catalog) -> String {
        let names = catalog.exercises.map { $0.otherNames.isEmpty ? $0.name : "\($0.name) (also \($0.otherNames.joined(separator: ", ")))" }
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = ["EXERCISES IN THE APP\n" + names.joined(separator: "\n")]
        if !typed.isEmpty { parts.append("WHAT THEY TYPED\n" + typed) }
        parts += pictures.map { "TEXT OF A SCREENSHOT\n" + $0 }
        return parts.joined(separator: "\n\n")
    }

    /// The model's names are looked up, so an exercise it made up ends as missing.
    static func drafts(_ replies: [WorkoutReply], catalog: Catalog) -> [WorkoutDraft] {
        replies.compactMap { reply in
            var draft = WorkoutDraft(name: reply.name.trimmingCharacters(in: .whitespacesAndNewlines), exercises: [])
            var groups: [[String]] = [], open = ""
            for line in reply.lines {
                if let exercise = catalog.named(line.match) ?? catalog.named(line.written) {
                    guard !groups.contains(where: { $0.contains(exercise.id) }) else { continue }
                    if !line.superset.isEmpty, line.superset == open { groups[groups.count - 1].append(exercise.id) } else { groups.append([exercise.id]) }
                    open = line.superset
                } else {
                    // Some models leave the sets on: "JM Press 3x10".
                    let written = (line.written.isEmpty ? line.match : line.written).replacing(#/[\s,:–-]*\d+\s*[x×]\s*\d.*$/#, with: "")
                    if !written.isEmpty, !draft.missing.contains(written) { draft.missing.append(written) }
                }
            }
            draft.exercises = ExerciseList(groups: groups)
            return draft.exercises.isEmpty && draft.missing.isEmpty ? nil : draft
        }
    }

    /// Text found in a picture, put back into lines. What stood side by side stays side by side, so the columns of a table
    /// can still be told apart. Frames have their origin at the bottom left, as Vision gives them.
    static func lines(_ pieces: [(text: String, frame: CGRect)]) -> String {
        var rows: [[(text: String, frame: CGRect)]] = []
        for piece in pieces.sorted(by: { $0.frame.midY > $1.frame.midY }) {
            if let first = rows.last?.first, (first.frame.minY...first.frame.maxY).contains(piece.frame.midY) {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.frame.minX < $1.frame.minX }.map(\.text).joined(separator: " | ") }.joined(separator: "\n")
    }
}
