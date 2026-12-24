// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// A log from another app, as its file tells it: Strong's and Hevy's CSV exports, or any table with the same columns.
struct ForeignLog: Sendable, Equatable {
    struct Entry: Sendable, Equatable {
        var name: String
        /// The same for neighbors that were done in turns.
        var superset: String?
        /// Weights and distances have no unit where the file does not say.
        var sets: [SetRow]
    }

    struct Session: Sendable, Equatable {
        var name: String
        var start: Date
        var end: Date
        var entries: [Entry]
    }

    /// Oldest first.
    var sessions: [Session]

    enum ReadError: LocalizedError {
        case unknown, empty
        var errorDescription: String? {
            switch self {
            case .unknown: String(localized: "This file isn't an export from Workouts, Strong or Hevy.")
            case .empty: String(localized: "There are no workouts in this file.")
            }
        }
    }

    init(sessions: [Session]) { self.sessions = sessions }

    init(csv text: String) throws {
        let table = CSV(text)
        guard let start = table.column("start time", "date"), let exercise = table.column("exercise title", "exercise name"),
              table.column("reps") != nil else { throw ReadError.unknown }
        let title = table.column("title", "workout name"), end = table.column("end time")
        let length = table.column("duration", "workout duration", "duration sec")
        let superset = table.column("superset id"), kind = table.column("set type"), order = table.column("set order")
        let reps = table.column("reps"), seconds = table.column("seconds", "duration seconds")
        var dates = DateReader()
        var sessions: [Session] = [], index: [String: Int] = [:]

        for row in table.rows {
            func cell(_ column: Int?) -> String { column.flatMap { row.indices.contains($0) ? row[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } ?? "" }
            func number(_ column: Int?) -> Double? { CSV.number(cell(column)) }
            let name = cell(exercise), mark = cell(order).lowercased()
            // Strong writes rests and notes as if they were sets.
            guard !name.isEmpty, !mark.hasPrefix("rest"), !mark.hasPrefix("note"), let begin = dates.date(cell(start)) else { continue }

            var values = SetValues(reps: number(reps).map { Int($0) }, seconds: number(seconds).map { Int($0.rounded()) })
            (values.weight, values.weightUnit) = table.measure("weight", row, ["kg": .kg, "kgs": .kg, "lbs": .lb, "lb": .lb])
            (values.distance, values.distanceUnit) = table.measure("distance", row, ["km": .km, "miles": .mi, "mi": .mi, "meters": .m, "m": .m, "feet": .ft, "ft": .ft])
            // They write 0 for what a set does not have.
            if let count = values.reps, count <= 0 { values.reps = nil }
            if let count = values.seconds, count <= 0 { values.seconds = nil }
            if let length = values.distance, length <= 0 { (values.distance, values.distanceUnit) = (nil, nil) }
            guard values.reps != nil || values.seconds != nil || values.distance != nil else { continue }
            let set = SetRow(isWarmUp: mark.hasPrefix("w") || cell(kind).lowercased().hasPrefix("warm"), values: values)

            let key = "\(cell(start))|\(cell(title))"
            let i = index[key] ?? sessions.count
            if i == sessions.count {
                index[key] = i
                let finish = dates.date(cell(end)) ?? begin + CSV.duration(cell(length))
                sessions.append(Session(name: cell(title), start: begin, end: max(begin, finish), entries: []))
            }
            if let same = sessions[i].entries.firstIndex(where: { $0.name == name }) {
                sessions[i].entries[same].sets.append(set)
            } else {
                sessions[i].entries.append(Entry(name: name, superset: superset.map { cell($0) }.flatMap { $0.isEmpty ? nil : $0 }, sets: [set]))
            }
        }
        guard !sessions.isEmpty else { throw ReadError.empty }
        self.sessions = sessions.sorted { $0.start < $1.start }
    }

    // MARK: What it leaves open

    private var values: some Sequence<SetValues> { sessions.lazy.flatMap(\.entries).flatMap(\.sets).map(\.values) }

    var needsWeightUnit: Bool { values.contains { ($0.weight ?? 0) != 0 && $0.weightUnit == nil } }

    /// With units for the numbers that came without. Nobody runs 400 miles in a set, so large distances are in meters.
    func with(_ weight: WeightUnit) -> ForeignLog {
        let isMeters = values.contains { ($0.distance ?? 0) >= 200 && $0.distanceUnit == nil }
        var copy = self
        for (s, session) in sessions.enumerated() {
            for (e, entry) in session.entries.enumerated() {
                for (i, set) in entry.sets.enumerated() {
                    if set.values.weight != nil, set.values.weightUnit == nil { copy.sessions[s].entries[e].sets[i].values.weightUnit = weight }
                    if set.values.distance != nil, set.values.distanceUnit == nil {
                        copy.sessions[s].entries[e].sets[i].values.distanceUnit = isMeters ? .m : weight == .lb ? .mi : .km
                    }
                }
            }
        }
        return copy
    }

    /// The exercises in it, the one done most often first.
    var names: [String] {
        var count: [String: Int] = [:], order: [String] = []
        for name in sessions.lazy.flatMap(\.entries).map(\.name) {
            if count[name] == nil { order.append(name) }
            count[name, default: 0] += 1
        }
        return order.enumerated().sorted { (count[$1.element]!, $0.offset) < (count[$0.element]!, $1.offset) }.map(\.element)
    }

    /// How an exercise was logged, going by its numbers.
    func kind(of name: String) -> ExerciseKind {
        Self.kind(sessions.flatMap(\.entries).filter { $0.name == name }.flatMap(\.sets).map(\.values))
    }

    static func kind(_ sets: [SetValues]) -> ExerciseKind {
        let hasWeight = sets.contains { ($0.weight ?? 0) != 0 }
        if sets.contains(where: { $0.reps != nil }) { return hasWeight ? .weighted : .bodyweight }
        if sets.contains(where: { $0.distance != nil }) { return hasWeight ? .carry : .cardio }
        return .hold
    }

    /// A new exercise for a name the app does not have.
    func newExercise(_ name: String) -> CustomExercise {
        let words = Catalog.nameWords(name)
        let equipment = CustomExercise.equipment.dropFirst().filter { Catalog.nameWords($0).isSubset(of: words) }.max { $0.count < $1.count }
        var exercise = CustomExercise(name: name, kind: kind(of: name), equipment: equipment)
        if exercise.kind == .weighted, equipment == "dumbbell" { exercise.implements = 2 }
        return exercise
    }
}

/// Finding the app's exercise for the name another app has for it.
extension Catalog {
    /// What an exercise of the same name would be, whatever the order: "Bench Press (Barbell)" is the Barbell Bench Press.
    /// Nil unless it is certain.
    func same(as name: String) -> Exercise? {
        let key = SearchText.key(name), words = Self.nameWords(name)
        guard !words.isEmpty else { return nil }
        return exercises.first { SearchText.key($0.name) == key || $0.otherNames.contains { SearchText.key($0) == key } }
            ?? exercises.first { ([$0.name] + $0.otherNames).contains { Self.nameWords($0) == words } }
            ?? exercises.first { exercise in
                ([exercise.name] + exercise.otherNames).contains { name in
                    Self.tools(of: exercise).contains { Self.nameWords(name).union($0) == words }
                }
            }
    }

    /// The most similar one, for the user to check. Nil when nothing comes close.
    func similar(to name: String) -> Exercise? {
        let words = Self.nameWords(name)
        let tools = Self.tools.intersection(words)
        func score(_ exercise: Exercise) -> Double {
            let own = Self.nameWords(exercise.name), all = Self.tools(of: exercise).reduce(own) { $0.union($1) }
            // A cable is not a dumbbell.
            if !tools.isEmpty, all.isDisjoint(with: tools) { return 0 }
            return Double(words.intersection(all).count) / Double(words.union(own).count)
        }
        return exercises.map { ($0, score($0)) }.filter { $0.1 > 0.5 }.max { ($0.1, $1.0.name.count) < ($1.1, $0.0.name.count) }?.0
    }

    private static let tools: Set<String> = ["barbell", "dumbbell", "cable", "machine", "smith", "kettlebell", "band", "bodyweight", "plate", "trap", "ez"]

    /// The ways other apps write what an exercise is done with. They call every single-purpose machine a machine.
    private static func tools(of exercise: Exercise) -> [Set<String>] {
        guard let equipment = exercise.equipment else { return [nameWords(Exercise.noEquipment)] }
        let words = nameWords(equipment)
        if equipment == "lat_pulldown_machine" { return [words, ["machine"], ["cable"]] }
        return CustomExercise.equipment.contains(equipment) ? [words] : [words, ["machine"]]
    }

    /// The words of a name without their endings, so that "Triceps" is "tricep".
    static func nameWords(_ name: String) -> Set<String> {
        Set(name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map { word in
            let word = String(word)
            if word.hasSuffix("ches") || word.hasSuffix("sses") { return String(word.dropLast(2)) }
            return word.count > 2 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
        }).subtracting(["the", "with", "a", "on", "s"])
    }
}

/// A table in a text file, with commas, semicolons or tabs between its cells.
struct CSV {
    let rows: [[String]]
    /// The names of the columns in small letters and without punctuation: "Weight (kg)" and "weight_kg" are both "weight kg".
    private let columns: [String]

    init(_ text: String) {
        let scalars = Array((text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text).unicodeScalars)
        let head = scalars.prefix { $0 != "\n" && $0 != "\r" }
        let separator = ([",", ";", "\t"] as [Unicode.Scalar]).max { a, b in head.count { $0 == a } < head.count { $0 == b } } ?? ","
        var rows: [[String]] = [], row: [String] = [], cell = String.UnicodeScalarView(), isQuoted = false, i = 0
        func endCell() { row.append(String(cell)); cell = .init() }
        func endRow() {
            endCell()
            if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
            row = []
        }
        while i < scalars.count {
            let scalar = scalars[i]
            if isQuoted {
                if scalar != "\"" { cell.append(scalar) } else if i + 1 < scalars.count, scalars[i + 1] == "\"" { cell.append(scalar); i += 1 } else { isQuoted = false }
            } else {
                switch scalar {
                case "\"": isQuoted = true
                case separator: endCell()
                case "\n", "\r": endRow()
                default: cell.append(scalar)
                }
            }
            i += 1
        }
        endRow()
        columns = (rows.first ?? []).map { name in name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }
        self.rows = Array(rows.dropFirst())
    }

    /// The first of these there is.
    func column(_ names: String...) -> Int? { names.lazy.compactMap { columns.firstIndex(of: $0) }.first }

    /// A number whose unit is in the column's name, in a column of its own, or nowhere. Of two columns for it, the one that is filled in.
    func measure<Unit>(_ name: String, _ row: [String], _ units: [String: Unit]) -> (Double?, Unit?) {
        func cell(_ i: Int) -> String { row.indices.contains(i) ? row[i].trimmingCharacters(in: .whitespacesAndNewlines) : "" }
        var zero: (Double?, Unit?) = (nil, nil)
        for (i, column) in columns.enumerated() where column.hasPrefix(name) {
            let rest = column.dropFirst(name.count).trimmingCharacters(in: .whitespaces)
            guard rest.isEmpty || units[rest] != nil, let value = Self.number(cell(i)) else { continue }
            let unit = units[rest] ?? columns.firstIndex(of: "\(name) unit").flatMap { units[cell($0).lowercased()] }
            if value != 0 { return (value, unit) }
            zero = (0, unit)
        }
        return zero
    }

    /// Also with a decimal comma.
    static func number(_ text: String) -> Double? {
        let value = Double(text) ?? Double(text.replacingOccurrences(of: ",", with: "."))
        return value.flatMap { $0.isFinite && abs($0) < 100_000 ? $0 : nil }
    }

    /// "1h 12m", "45m", "1:12:30" or a number of seconds. Nobody trains for more than a day.
    static func duration(_ text: String) -> TimeInterval {
        let length = seconds(text)
        return length > 0 && length <= 86_400 ? length : 0
    }

    private static func seconds(_ text: String) -> TimeInterval {
        if let seconds = Double(text) { return seconds }
        if text.contains(":") { return text.split(separator: ":").compactMap { Double($0) }.reduce(0) { $0 * 60 + $1 } }
        var total = 0.0, digits = ""
        for character in text.lowercased() {
            if character.isNumber { digits.append(character); continue }
            guard let count = Double(digits), let length = ["h": 3600.0, "m": 60, "s": 1][character] else { continue }
            total += count * length
            digits = ""
        }
        return total
    }
}

/// Reads the dates these files have. The same text comes once per set, so each is read once.
private struct DateReader {
    private var known: [String: Date?] = [:]
    private let formatters: [DateFormatter] = [Locale(identifier: "en_US_POSIX"), .current].flatMap { locale in
        ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "d MMM yyyy, HH:mm", "MMM d, yyyy, h:mm a", "MMM d, yyyy h:mm a", "MMM d, yyyy, HH:mm",
         "yyyy-MM-dd'T'HH:mm:ss"].map { format in
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.dateFormat = format
            return formatter
        }
    }

    mutating func date(_ text: String) -> Date? {
        if let date = known[text] { return date }
        let date = text.isEmpty ? nil : formatters.lazy.compactMap { $0.date(from: text) }.first ?? (try? Date(text, strategy: .iso8601))
        known[text] = .some(date)
        return date
    }
}
