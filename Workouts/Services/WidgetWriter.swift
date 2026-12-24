// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import CryptoKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers
import WidgetKit

/// Keeps the widgets, and the names Shortcuts knows, in step with the library.
@MainActor
enum WidgetWriter {
    /// What goes to the widgets, with the muscles lit in each picture it names.
    struct Content: Equatable, Sendable {
        var snapshot: WidgetSnapshot
        var pictures: [String: [String: Double]]
        var figure: Sex
    }

    /// Follows the app until it is gone.
    static func follow(_ app: AppModel) {
        guard let folder = WidgetSnapshot.folder, let kit = app.media.bodyMap else { return }
        Task { [weak app] in
            var last: Content?
            for await content in Observations.untilFinished({ [weak app] in app.map { .next(Content($0)) } ?? .finish }) where content != last {
                last = content
                await write(content, to: folder, kit)
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
        Task { [weak app] in
            var last: [String]?
            for await names in Observations.untilFinished({ [weak app] in app.map { .next($0.library.workouts.map(\.name)) } ?? .finish }) where names != last {
                last = names
                WorkoutsShortcuts.updateAppShortcutParameters()
            }
        }
    }

    @concurrent static func write(_ content: Content, to folder: URL, _ kit: BodyMapKit) async {
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, muscles) in content.pictures where !files.fileExists(atPath: folder.appending(path: name).path) {
            let crop = BodyMap.crop(muscles, closeUp: false), rows = crop.rows(content.figure)
            guard let image = kit.render(muscles, figure: content.figure.rawValue, sides: [.front, .back],
                                         height: Int(420 / (rows.upperBound - rows.lowerBound)), rows: rows),
                  let file = CGImageDestinationCreateWithURL(folder.appending(path: name) as CFURL, UTType.png.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(file, image, nil)
            CGImageDestinationFinalize(file)
        }
        guard (try? content.snapshot.write(folder)) != nil else { return }
        for old in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where old.hasSuffix(".png") && !content.snapshot.pictures.contains(old) {
            try? files.removeItem(at: folder.appending(path: old))
        }
    }
}

extension WidgetWriter.Content {
    /// Plans further ahead can wait until the app was opened again.
    private static let days = 14

    @MainActor init(_ app: AppModel) {
        let library = app.library, figure = app.settings.sex, today = app.today
        var pictures: [String: [String: Double]] = [:]
        func picture(_ ids: [String]) -> String {
            let muscles = MuscleLight.intensities(for: ids.compactMap { library.catalog[$0] })
            let text = figure.rawValue + muscles.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value)" }.joined()
            let name = SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() + ".png"
            pictures[name] = muscles
            return name
        }
        func card(_ day: DayKey) -> WidgetSnapshot.Card? {
            if let plan = library.openPlans(on: day).first {
                if plan.isRest { return .init(state: .rest, title: String(localized: "Rest day"), picture: picture([])) }
                let last = plan.workoutID.flatMap(library.history.last(workoutID:))
                return .init(state: .planned, plan: plan.id, title: plan.name, detail: Format.exercises(plan.exerciseIDs.count),
                             length: last.map { String(localized: "Last time \(Format.minutes($0.duration))") }, picture: picture(plan.exerciseIDs))
            }
            guard let done = library.history.sessions(on: day).last else { return nil }
            return .init(state: .done, title: done.name, detail: Format.exercises(done.exercises.count),
                         length: Format.minutes(done.duration), picture: picture(done.exercises.map(\.exerciseID)))
        }
        var running: WidgetSnapshot.Card?
        if let session = app.engine?.session {
            running = .init(state: .running, title: session.name, startedAt: session.startedAt, picture: picture(session.original.ids))
        }
        let days = (0..<Self.days).compactMap { i in
            let day = today.adding(i)
            return card(day).map { WidgetSnapshot.Day(day: day, card: $0) }
        }
        snapshot = WidgetSnapshot(log: library.dayLog, running: running, days: days, body: picture([]))
        self.pictures = pictures
        self.figure = figure
    }
}
