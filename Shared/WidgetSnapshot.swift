// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What the widgets show. The app writes it for the days ahead too, so they turn over at midnight without the app.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct Card: Codable, Equatable, Sendable {
        enum State: String, Codable { case planned, running, done, rest }
        var state: State
        /// What Start begins.
        var plan: UUID?
        var title: String
        /// "6 exercises"
        var detail: String?
        /// "Last time 52 min", or how long it took.
        var length: String?
        var startedAt: Date?
        /// The name of the body map's file.
        var picture: String?
    }

    struct Day: Codable, Equatable, Sendable { var day: DayKey; var card: Card }

    var log: DayLog
    /// The workout that runs, whatever the day.
    var running: Card?
    /// Today and the days ahead, only those with something on them.
    var days: [Day]
    /// The body with nothing lit.
    var body: String?

    /// The same later: the day may have changed since it was written.
    func on(_ day: DayKey) -> (card: Card?, log: DayLog) {
        var log = log
        log.today = day
        return (running ?? days.first { $0.day == day }?.card, log)
    }

    // MARK: Its files

    /// Shared by the app and its widgets. Nil without the entitlement.
    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.abdeen.workouts")?.appending(path: "Widgets")
    }

    private static let file = "snapshot.json"

    static func read(_ folder: URL? = folder) -> WidgetSnapshot? {
        guard let folder, let data = try? Data(contentsOf: folder.appending(path: file)) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// The pictures it names have to be there first.
    func write(_ folder: URL) throws { try JSONEncoder().encode(self).write(to: folder.appending(path: Self.file), options: .atomic) }

    var pictures: Set<String> { Set((days.map(\.card.picture) + [running?.picture, body]).compactMap { $0 }) }
}

/// Where a tap on a widget leads.
enum WidgetLink: String {
    case today, progress
    var url: URL { URL(string: "workouts:\(rawValue)")! }
    init?(_ url: URL) { self.init(rawValue: url.absoluteString.replacingOccurrences(of: "workouts:", with: "")) }
}
