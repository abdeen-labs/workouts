// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI
import UniformTypeIdentifiers

/// Profile > Import data. Reads a file, shows what is in it, and adds it once the user says so.
struct ImportPage: View {
    private enum Source: Sendable {
        case own(ExportFile)
        case foreign(ForeignLog)

        init(_ url: URL) throws {
            let isOpen = url.startAccessingSecurityScopedResource()
            defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            if data.first(where: { !" \n\r\t".utf8.contains($0) }) == UInt8(ascii: "{") {
                guard let file = try? ExportFile(json: data) else { throw ForeignLog.ReadError.unknown }
                self = .own(file)
            } else {
                guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ?? String(data: data, encoding: .isoLatin1) else {
                    throw ForeignLog.ReadError.unknown
                }
                self = .foreign(try ForeignLog(csv: text))
            }
        }
    }

    private struct Name: Identifiable { let id: String }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isChoosing = false
    @State private var source: Source?
    @State private var matches: [String: ForeignLog.Match] = [:]
    /// Those the app has under another name, or not at all.
    @State private var unsure: [String] = []
    @State private var weight = WeightUnit.lb
    @State private var keepsWorkouts = true
    @State private var matching: Name?
    @State private var problem: String?
    @State private var added: Int?

    var body: some View {
        SettingsFrame(title: String(localized: "Import data")) {
            if let added {
                if added > 0 { Explanation("\(added) workouts imported.") } else { Explanation("Imported.") }
                Button("Done") { dismiss() }.buttonStyle(.wide).padding(.top, 24)
            } else if let source {
                preview(source)
            } else {
                Explanation("From an export of this app, or a CSV export from Strong or Hevy.")
                if let problem { Text(problem).type(15).padding(.top, 14) }
                Button("Choose file") { isChoosing = true }.buttonStyle(.wide).padding(.top, 24)
            }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.json, .commaSeparatedText, .tabSeparatedText, .plainText]) { result in
            if case .success(let url) = result { Task { await read(url) } }
        }
        .sheet(item: $matching) { name in
            PickerSheet(picksOne: true) { exercises, _ in if let exercise = exercises.first { matches[name.id] = .known(exercise.id) } }
        }
        .haptic(on: problem) { $1 == nil ? nil : .failure }
        .haptic(on: added) { $1 == nil ? nil : .success }
        #if DEBUG
        .task { if let path = UserDefaults.standard.string(forKey: "file") { await read(URL(filePath: path)) } }
        #endif
    }

    @ViewBuilder private func preview(_ source: Source) -> some View {
        let file = file(source), sessions = app.library.new(in: file), known = file.sessions.count - sessions.count
        // One from this app can also have only workouts and plans.
        let isOwn = if case .own = source { true } else { false }
        HStack(alignment: .top, spacing: 0) {
            Stat(value: sessions.count.formatted(), label: sessions.count == 1 ? String(localized: "workout") : String(localized: "workouts"))
            let sets = sessions.reduce(0) { $0 + $1.exercises.reduce(0) { $0 + $1.sets.count(where: { $0.warmUp != true }) } }
            Stat(value: sets.formatted(), label: sets == 1 ? String(localized: "set") : String(localized: "sets"))
            let exercises = Set(sessions.flatMap(\.exercises).map(\.id)).count
            Stat(value: exercises.formatted(), label: exercises == 1 ? String(localized: "exercise") : String(localized: "exercises"))
        }
        .padding(.top, 8)
        if let first = sessions.map(\.day).min(), let last = sessions.map(\.day).max() {
            Text((first.date()..<max(last.date(), first.date() + 1)).formatted(.interval.year().month(.abbreviated).day()))
                .type(15, digits: true).foregroundStyle(Palette.secondary).padding(.top, 14)
        }
        if known > 0 { Text("\(known) workouts are already in your log.").type(15).foregroundStyle(Palette.secondary).padding(.top, 6) }
        if case .foreign(let log) = source {
            if log.needsWeightUnit {
                SectionLabel(String(localized: "Weights in this file")).padding(.top, 26).padding(.bottom, 4)
                ForEach(WeightUnit.allCases, id: \.self) { unit in ChoiceRow(title: unit.title, isOn: weight == unit) { weight = unit } }
            }
            if !unsure.isEmpty {
                SectionLabel(String(localized: "Check these exercises")).padding(.top, 26).padding(.bottom, 4)
                ForEach(unsure, id: \.self) { match($0) }
            }
            let repeated = log.repeated.count { name in !app.library.workouts.contains { $0.name == name } }
            if repeated > 0 {
                Toggle(isOn: $keepsWorkouts) { Text("Also save \(repeated) workouts you repeat").type(17, .medium) }
                    .toggleStyle(PlainSwitch()).padding(.vertical, 8).frame(minHeight: 64).hairline().padding(.top, unsure.isEmpty ? 20 : 0)
            }
        }
        if !sessions.isEmpty || isOwn {
            Button("Import") {
                app.add(file)
                added = sessions.count
            }
            .buttonStyle(.wide)
            .padding(.top, 28)
        }
        Button { self.source = nil } label: {
            Text("Choose another file").type(15, .medium).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.quiet)
        .padding(.top, 6)
    }

    private func match(_ name: String) -> some View {
        let row = SheetRow(title: name, detail: exercise(matches[name])) { RowValue() }
        return Group {
            if case .known = matches[name] {
                Menu {
                    Button("Choose exercise", systemImage: "magnifyingglass") { matching = Name(id: name) }
                    Button("Add as a new exercise", systemImage: "plus") { matches[name] = .new }
                } label: { row }
            } else {
                Button { matching = Name(id: name) } label: { row }
            }
        }
        .buttonStyle(.quiet)
    }

    private func exercise(_ match: ForeignLog.Match?) -> String {
        if case .known(let id) = match, let exercise = app.catalog[id] { return exercise.name }
        return String(localized: "New exercise")
    }

    private func file(_ source: Source) -> ExportFile {
        switch source {
        case .own(let file): file
        case .foreign(let log): log.with(weight).file(matches, catalog: app.catalog, workouts: app.library.workouts.map { ($0.id, $0.name) },
                                                      keepsWorkouts: keepsWorkouts, now: app.now())
        }
    }

    private func read(_ url: URL) async {
        problem = nil
        let catalog = app.catalog
        weight = app.settings.units.weight
        do {
            let (source, found) = try await Task.detached {
                let source = try Source(url)
                guard case .foreign(let log) = source else { return (source, [(name: String, match: ForeignLog.Match, isSure: Bool)]()) }
                return (source, log.names.map { name in
                    if let same = catalog.same(as: name) { return (name, .known(same.id), true) }
                    return (name, catalog.similar(to: name).map { .known($0.id) } ?? .new, false)
                })
            }.value
            matches = Dictionary(found.map { ($0.name, $0.match) }) { first, _ in first }
            unsure = found.filter { !$0.isSure }.map(\.name)
            self.source = source
        } catch { problem = error.localizedDescription }
    }
}
