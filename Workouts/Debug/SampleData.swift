// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

#if DEBUG
import SwiftData
import SwiftUI

/// Made-up logs to try the app with, picked in Settings. Each has a store, settings and a photo of its own, so the user's
/// log is never touched. What is changed in one stays until it is started over. Only the Coach's keys and model are the
/// user's own.
@MainActor
enum SampleData: String, CaseIterable {
    case year, week, empty

    nonisolated static let chosen = Notification.Name("SampleDataChosen")
    /// Logs that were open before. Views on their way out still read them.
    static var retired: [AppModel] = []

    private static let root = URL.applicationSupportDirectory.appending(path: "Samples")

    /// Nil is the user's own log.
    static var current: SampleData? { UserDefaults.standard.string(forKey: "sample").flatMap(Self.init) }

    /// Opens a fresh copy, or the user's own log again.
    static func choose(_ sample: SampleData?) {
        UserDefaults.standard.set(sample?.rawValue, forKey: "sample")
        // A new folder and not an emptied one, because the old store is still open.
        UserDefaults.standard.set(sample == nil ? nil : UUID().uuidString, forKey: "sampleFolder")
        NotificationCenter.default.post(name: chosen, object: nil)
    }

    /// The sample that was picked. Nil when the app should open the user's own log.
    static func model() throws -> AppModel? {
        let name = UserDefaults.standard.string(forKey: "sampleFolder")
        if retired.isEmpty {
            for old in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where old.lastPathComponent != name {
                try? FileManager.default.removeItem(at: old)
            }
        }
        guard let current, let name else { return nil }
        func open(_ name: String) throws -> AppModel { try current.model(folder: root.appending(path: name), suite: "sample", keys: .app, coachSetup: .standard) }
        do { return try open(name) } catch {
            // Saved by a build with other models. It is made up, so it starts over.
            let fresh = UUID().uuidString
            UserDefaults.standard.set(fresh, forKey: "sampleFolder")
            return try open(fresh)
        }
    }

    /// Fills the folder the first time it is opened.
    func model(folder: URL, suite: String, keys: KeyStore, coachSetup: UserDefaults) throws -> AppModel {
        let isNew = !FileManager.default.fileExists(atPath: folder.path), today = DayKey(Date())
        let defaults = UserDefaults(suiteName: suite)!
        if isNew {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defaults.removePersistentDomain(forName: suite)
            defaults.set(today.adding(-daysOfUse).description, forKey: "firstUse")
            defaults.set(coachSetup.data(forKey: "units"), forKey: "units")
        }
        let container = try Store.container(at: folder.appending(path: "default.store")), catalog = try Catalog.bundled()
        if isNew {
            let seed = Seed(context: container.mainContext, catalog: catalog, today: today)
            switch self {
            case .year:
                seed.fill()
                Seed.chats(5).forEach(container.mainContext.insert)
            case .week: seed.fillWeek()
            case .empty: break
            }
            try container.mainContext.save()
        }
        return AppModel(container: container, catalog: catalog, defaults: defaults, presence: WorkoutPresence(), health: HealthWriter(), heart: HeartMonitor(),
                        keys: keys, coachSetup: coachSetup, folder: folder)
    }

    private var daysOfUse: Int { switch self { case .year: 420; case .week: 6; case .empty: 0 } }

    var title: String { switch self { case .year: "One year of training"; case .week: "First week"; case .empty: "Empty" } }
    var detail: String {
        switch self {
        case .year: "148 workouts, rest and missed days, 5 chats"
        case .week: "3 workouts, one planned for today"
        case .empty: "Starts with no data"
        }
    }
}

/// Plain strings, so none of this ends up with the translators.
struct SampleDataPage: View {
    var body: some View {
        let current = SampleData.current
        SettingsFrame(title: "Sample data") {
            ChoiceRow(title: "My log", isOn: current == nil) { if current != nil { SampleData.choose(nil) } }
            ForEach(SampleData.allCases, id: \.self) { sample in
                ChoiceRow(title: sample.title, detail: sample.detail, isOn: current == sample) { if current != sample { SampleData.choose(sample) } }
            }
            if let current {
                Button { SampleData.choose(current) } label: { SheetRow(title: "Reset sample data", isQuiet: true) { EmptyView() } }.buttonStyle(.quiet)
            }
        }
    }
}
#endif
