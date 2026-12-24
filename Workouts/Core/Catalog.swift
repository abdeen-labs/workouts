// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// All exercises, in memory, read once from the app bundle.
struct Catalog: Sendable {
    let exercises: [Exercise]
    private let byID: [String: Exercise]

    enum LoadError: Error { case missing(String) }

    /// - Parameter removed: Known by their ids because they are in the log, and offered nowhere.
    init(exercises: [Exercise], removed: [Exercise] = []) {
        self.exercises = exercises.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        byID = Dictionary((exercises + removed).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// With the user's own exercises among the others.
    func with(_ own: [Exercise], removed: [Exercise]) -> Catalog {
        own.isEmpty && removed.isEmpty ? self : Catalog(exercises: exercises + own, removed: removed)
    }

    /// `own` holds the exercises the dataset does not have. Where both have one, the dataset's is used.
    init(json: Data, own: Data, overrides: Data, language: String = "en") throws {
        struct File: Decodable { let exercises: [ExerciseRecord] }
        struct Overrides: Decodable { let overrides: [String: ExerciseOverride] }
        let dataset = try JSONDecoder().decode(File.self, from: json).exercises
        let known = Set(dataset.map(\.id))
        let records = try dataset + JSONDecoder().decode(File.self, from: own).exercises.filter { !known.contains($0.id) }
        let fixes = try JSONDecoder().decode(Overrides.self, from: overrides).overrides
        self.init(exercises: records.map { Exercise($0, override: fixes[$0.id], language: language) })
    }

    static func bundled(_ bundle: Bundle = .main) throws -> Catalog {
        guard let json = bundle.url(forResource: "exercises", withExtension: "json", subdirectory: "RepDB") else {
            throw LoadError.missing("RepDB/exercises.json")
        }
        func resource(_ name: String) throws -> Data {
            guard let url = bundle.url(forResource: name, withExtension: "json") else { throw LoadError.missing("\(name).json") }
            return try Data(contentsOf: url)
        }
        return try Catalog(json: Data(contentsOf: json), own: resource("OwnExercises"), overrides: resource("ExerciseOverrides"),
                           language: bundle.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en")
    }

    subscript(id: String) -> Exercise? { byID[id] }

    /// The exercise with this name, or the only one the search finds for it.
    func named(_ name: String) -> Exercise? {
        let key = SearchText.key(name)
        guard !key.isEmpty else { return nil }
        if let exercise = exercises.first(where: { SearchText.key($0.name) == key }) ?? exercises.first(where: { $0.otherNames.contains { SearchText.key($0) == key } }) {
            return exercise
        }
        let found = search(name)
        return found.count == 1 ? found[0] : nil
    }

    /// At most five that share the most words with a name there is no exercise for.
    func closest(to name: String) -> [Exercise] {
        let terms = SearchText.terms(name)
        return Array(exercises.map { ($0, terms.count(where: $0.searchText.matches)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(5).map(\.0))
    }

    /// At most five. Same variation group first choice, sharing a primary muscle ahead of not; with no group, the
    /// same primary muscle and mechanic. Ties go to the closest match by muscles, then by name.
    func swaps(for exercise: Exercise, excluding used: Set<String> = []) -> [Exercise] {
        let primary = Set(exercise.primaryMuscles)
        let candidates = exercises.filter { other in
            guard other.id != exercise.id, !used.contains(other.id) else { return false }
            if let group = exercise.variationGroup { return other.variationGroup == group }
            // Nobody asks for the mechanic of an exercise they made.
            let isAlike = other.mechanic == exercise.mechanic || other.isOwn || exercise.isOwn
            return isAlike && !primary.isDisjoint(with: other.primaryMuscles)
        }
        let words = Self.words(exercise.name)
        func score(_ other: Exercise) -> (Int, Int, Int) {
            (primary.isDisjoint(with: other.primaryMuscles) ? 0 : 1,
             words.intersection(Self.words(other.name)).count,
             Set(exercise.secondaryMuscles).intersection(other.secondaryMuscles).count)
        }
        return Array(candidates.map { ($0, score($0)) }.sorted { $0.1 > $1.1 }.prefix(5).map(\.0))
    }

    private static func words(_ name: String) -> Set<String> {
        Set(name.lowercased().split { !$0.isLetter }.map(String.init))
    }

    /// Every word typed has to begin a word of the name, or of another name for the exercise, in any order.
    func search(_ text: String, muscles: Set<MuscleGroup> = [], equipment: Set<String> = []) -> [Exercise] {
        let terms = SearchText.terms(text)
        return exercises.filter { exercise in
            if !muscles.isEmpty, muscles.isDisjoint(with: exercise.primaryMuscles.compactMap(MuscleGroup.init(slug:))) { return false }
            if !equipment.isEmpty, !equipment.contains(exercise.equipment ?? Exercise.noEquipment) { return false }
            return terms.allSatisfy(exercise.searchText.matches)
        }
    }
}

extension Catalog {
    /// Every kind of equipment, most used first, with bodyweight where it falls.
    var equipment: [String] {
        var count: [String: Int] = [:]
        for exercise in exercises { count[exercise.equipment ?? Exercise.noEquipment, default: 0] += 1 }
        return count.keys.sorted { (count[$1]!, $0) < (count[$0]!, $1) }
    }
}

extension Exercise {
    static let noEquipment = "bodyweight"
}

/// The names of an exercise, ready to be searched.
struct SearchText: Sendable {
    /// Each name from each of its words to the end, without gaps, so that "pullup" finds Pull-Up.
    private let runs: [String]

    init(_ names: [String]) {
        runs = names.flatMap { name in
            let words = Self.words(name)
            return words.indices.map { words[$0...].joined() }
        }
    }

    func matches(_ term: [String]) -> Bool {
        term.contains { form in runs.contains { $0.hasPrefix(form) } }
    }

    /// For each word typed, the forms that count as that word: itself, its singular, or what it is short for.
    static func terms(_ text: String) -> [[String]] {
        words(text).map { word in
            var forms = [word]
            if word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") {
                forms.append(String(word.dropLast()))
                if word.hasSuffix("es") { forms.append(String(word.dropLast(2))) }
            }
            return forms + forms.compactMap { shorthand[$0] }
        }
    }

    /// A name without case, gaps and punctuation.
    static func key(_ name: String) -> String { words(name).joined() }

    private static let shorthand = [
        "db": "dumbbell", "bb": "barbell", "kb": "kettlebell", "rdl": "romaniandeadlift", "ohp": "overheadpress",
        "military": "overhead", "flye": "fly", "flies": "fly",
    ]

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
