// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    @State private var route = SettingsRoute { $0.path = [.coach] }

    var body: some View {
        SettingsStack(route: route) { rows }
            #if DEBUG
            .onAppear { if let page = DebugPages.page { route.path = page } }
            #endif
    }

    private var rows: some View {
        let settings = app.settings
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Settings").type(28, .semibold, em: -0.02).padding(.top, 14).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                row("Units", "\(settings.units.weight.rawValue) · \(Format.unit(settings.units.distance))", .units)
                row("Body", settings.sex.title, .body)
                row("Your exercises", app.library.ownExercises.isEmpty ? nil : app.library.ownExercises.count.formatted(), .exercises)
                row("Reminders", reminders, .reminders)
                row("Apple Health", settings.healthIsOn ? String(localized: "On") : String(localized: "Off"), .health)
                row("Coach", coach, .coach)
                ShareLink(item: ExportedLog(library: app.library), preview: SharePreview(String(localized: "Workouts export"))) {
                    SheetRow(title: String(localized: "Export data")) { RowValue() }
                }
                .buttonStyle(.quiet)
                row("Import data", nil, .importing)
                row("Credits and licenses", nil, .sources)
                #if DEBUG
                Button { route.path.append(.samples) } label: { SheetRow(title: "Sample data") { RowValue(value: SampleData.current?.title ?? "Off") } }
                    .buttonStyle(.quiet)
                #endif
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.sheet)
    }

    private var reminders: String {
        let isOn = !app.notificationsAreDenied && (app.settings.workoutReminder.isOn || app.settings.streakReminder.isOn)
        return isOn ? String(localized: "On") : String(localized: "Off")
    }

    private var coach: String {
        if !app.settings.coachIsOn { return String(localized: "Off") }
        return app.coach.choice?.model.name ?? (app.coach.providers.isEmpty ? String(localized: "No API key") : String(localized: "Choose a model"))
    }

    private func row(_ title: LocalizedStringResource, _ value: String?, _ page: SettingsPage) -> some View {
        Button { route.path.append(page) } label: { SheetRow(title: String(localized: title)) { RowValue(value: value) } }
            .buttonStyle(.quiet)
    }
}

/// The export, written only when the user picks where it goes.
private struct ExportedLog: Transferable {
    let library: Library

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            let (data, day) = try await MainActor.run { (try item.library.export().data(), item.library.today) }
            let file = URL.temporaryDirectory.appending(path: "Workouts \(day).json")
            try data.write(to: file, options: .atomic)
            return SentTransferredFile(file)
        }
    }
}
