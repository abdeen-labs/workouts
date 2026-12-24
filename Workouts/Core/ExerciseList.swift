// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What a workout is made of, in order. Several exercises in one group are a superset: they are done in turns.
struct ExerciseList: Codable, Sendable, Equatable, ExpressibleByArrayLiteral {
    private(set) var groups: [[String]]

    init(groups: [[String]]) { self.groups = groups.filter { !$0.isEmpty } }
    init(_ ids: [String]) { groups = ids.map { [$0] } }
    init(arrayLiteral ids: String...) { self.init(ids) }

    /// Written as plain nested lists.
    init(from decoder: Decoder) throws { self.init(groups: try decoder.singleValueContainer().decode([[String]].self)) }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(groups)
    }

    var ids: [String] { groups.flatMap { $0 } }
    var isEmpty: Bool { groups.isEmpty }

    /// Without the exercises that fail the test. A superset of one is an exercise.
    func filter(_ isIncluded: (String) -> Bool) -> ExerciseList { ExerciseList(groups: groups.map { $0.filter(isIncluded) }) }
}

/// Arranging exercises, the same in the builder and in a running workout.
extension Array {
    /// Makes one superset of a group and the one after it.
    mutating func joinNext<T>(_ index: Int) where Element == [T] {
        guard indices.contains(index), indices.contains(index + 1) else { return }
        self[index] += remove(at: index + 1)
    }

    /// Takes one exercise out of its superset and puts it right after it.
    mutating func separate<T>(_ index: Int, _ member: Int) where Element == [T] {
        guard indices.contains(index), self[index].count > 1, self[index].indices.contains(member) else { return }
        let item = self[index].remove(at: member)
        insert([item], at: index + 1)
    }

    /// Takes one exercise out altogether.
    mutating func remove<T>(_ index: Int, _ member: Int) where Element == [T] {
        guard indices.contains(index), self[index].indices.contains(member) else { return }
        self[index].remove(at: member)
        if self[index].isEmpty { remove(at: index) }
    }

    /// Neighbors of the same superset together, everything else on its own.
    func supersets(_ superset: (Element) -> UUID?) -> [[Element]] {
        var groups: [[Element]] = []
        for element in self {
            if let id = superset(element), let last = groups.last?.last, superset(last) == id {
                groups[groups.count - 1].append(element)
            } else {
                groups.append([element])
            }
        }
        return groups
    }
}
