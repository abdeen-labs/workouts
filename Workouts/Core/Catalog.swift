// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// All exercises, in memory, read once from the app bundle.
struct Catalog: Sendable {
    let exercises: [Exercise]
    private let byID: [String: Exercise]

    enum LoadError: Error { case missing(String) }

    init(exercises: [Exercise]) {
        self.exercises = exercises.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    init(json: Data, overrides: Data, language: String = "en") throws {
        struct File: Decodable { let exercises: [ExerciseRecord] }
        struct Overrides: Decodable { let overrides: [String: ExerciseOverride] }
        let records = try JSONDecoder().decode(File.self, from: json).exercises
        let fixes = try JSONDecoder().decode(Overrides.self, from: overrides).overrides
        self.init(exercises: records.map { Exercise($0, override: fixes[$0.id], language: language) })
    }

    static func bundled(_ bundle: Bundle = .main) throws -> Catalog {
        guard let json = bundle.url(forResource: "exercises", withExtension: "json", subdirectory: "RepDB") else {
            throw LoadError.missing("RepDB/exercises.json")
        }
        guard let overrides = bundle.url(forResource: "ExerciseOverrides", withExtension: "json") else {
            throw LoadError.missing("ExerciseOverrides.json")
        }
        return try Catalog(json: Data(contentsOf: json), overrides: Data(contentsOf: overrides),
                           language: bundle.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en")
    }

    subscript(id: String) -> Exercise? { byID[id] }

    /// At most five. Same variation group first choice, sharing a primary muscle ahead of not; with no group, the
    /// same primary muscle and mechanic. Ties go to the closest match by muscles, then by name.
    func swaps(for exercise: Exercise, excluding used: Set<String> = []) -> [Exercise] {
        let primary = Set(exercise.primaryMuscles)
        let candidates = exercises.filter { other in
            guard other.id != exercise.id, !used.contains(other.id) else { return false }
            if let group = exercise.variationGroup { return other.variationGroup == group }
            return other.mechanic == exercise.mechanic && !primary.isDisjoint(with: other.primaryMuscles)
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

    /// Every word typed has to appear in the name, in any order.
    func search(_ text: String, muscles: Set<MuscleGroup> = [], equipment: Set<String> = []) -> [Exercise] {
        let terms = text.split(whereSeparator: \.isWhitespace).map(String.init)
        return exercises.filter { exercise in
            if !muscles.isEmpty, muscles.isDisjoint(with: exercise.primaryMuscles.compactMap(MuscleGroup.init(slug:))) { return false }
            if !equipment.isEmpty, !equipment.contains(exercise.equipment ?? Exercise.noEquipment) { return false }
            return terms.allSatisfy { exercise.name.localizedStandardContains($0) }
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
