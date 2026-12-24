// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import PhotosUI
import SwiftUI

struct ProfileSheet: View {
    @Environment(AppModel.self) private var app
    @State private var route = SettingsRoute { $0.path = [.coach] }
    @State private var picked: PhotosPickerItem?
    @FocusState private var isNaming: Bool

    var body: some View {
        SettingsStack(route: route) { profile }
            #if DEBUG
            .onAppear { if let page = DebugPages.page { route.path = page } }
            #endif
    }

    private var profile: some View {
        @Bindable var settings = app.settings
        let log = app.library.dayLog
        return ScrollView {
            VStack(spacing: 0) {
                PhotosPicker(selection: $picked, matching: .images) { Avatar(size: 96) }
                    .buttonStyle(.quiet)
                    .accessibilityLabel(Text("Photo"))
                    .padding(.top, 24)
                TextField("Name", text: $settings.name, prompt: Text("Name").foregroundStyle(Palette.placeholder))
                    .type(22, .semibold, em: -0.01)
                    .multilineTextAlignment(.center)
                    .textContentType(.name)
                    .submitLabel(.done)
                    .focused($isNaming)
                    .frame(minHeight: Metric.touch)
                    .padding(.top, 2)
                HStack(alignment: .top, spacing: 0) {
                    let streak = log.currentStreak(), count = app.library.history.sessions.count
                    Stat(value: streak.formatted(), label: String(localized: "day streak"), alignment: .center)
                    Stat(value: count.formatted(), label: count == 1 ? String(localized: "workout") : String(localized: "workouts"), alignment: .center)
                    Stat(value: log.bestStreak().formatted(), label: String(localized: "best streak"), alignment: .center)
                }
                .padding(.top, 12)
                SectionLabel(String(localized: "Settings")).padding(.top, 26).padding(.bottom, 4)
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
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.sheet.onTapGesture { isNaming = false })
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { _ = settings.setPhoto(data) }
                picked = nil
            }
        }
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

/// The user's photo, or a figure until there is one.
struct Avatar: View {
    let size: CGFloat
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let photo = app.settings.photo {
                Image(decorative: photo, scale: 1).resizable().scaledToFill()
            } else if size > 60 {
                Text("Photo").type(12).foregroundStyle(Palette.secondary)
            } else {
                Icon("person", size: size * 0.4).foregroundStyle(Palette.secondary)
            }
        }
        .frame(width: size, height: size)
        .background(size > 60 ? Palette.key : Palette.sheet)
        .clipShape(.circle)
    }
}
