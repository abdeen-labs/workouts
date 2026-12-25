// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import PhotosUI
import SwiftUI

struct ProfileSheet: View {
    @Environment(AppModel.self) private var app
    @State private var route = SettingsRoute { $0.path = [.coach] }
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
                ProfilePhoto().padding(.top, 24)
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

/// The photo at the top of Profile, and what can be done with it.
private struct ProfilePhoto: View {
    @Environment(AppModel.self) private var app
    @State private var isPicking = false
    @State private var picked: NSItemProvider?
    @State private var cropping: PhotoTask?
    @State private var loading: Task<Void, Never>?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if app.settings.photo == nil {
                    Button { isPicking = true } label: { avatar }
                } else {
                    Menu {
                        Button("Choose photo", systemImage: "photo") { isPicking = true }
                        Button("Move and zoom", systemImage: "crop", action: adjust)
                        Button("Remove", systemImage: "trash") { app.settings.removePhoto() }
                    } label: { avatar }
                }
            }
            .buttonStyle(.quiet)
            .disabled(loading != nil)
            .accessibilityLabel(Text("Photo"))
            if let problem { Text(problem).type(14).foregroundStyle(Palette.secondary).multilineTextAlignment(.center) }
        }
        // Only once the picker is gone: a cover that opens while it is still closing ends up under the status bar.
        .sheet(isPresented: $isPicking, onDismiss: load) {
            PhotoPicker {
                picked = $0
                isPicking = false
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $cropping) { PhotoCropView($0) }
        .haptic(on: problem) { $1 == nil ? nil : .failure }
        .onDisappear { loading?.cancel() }
    }

    private var avatar: some View {
        Avatar(size: 96)
            .opacity(loading == nil ? 1 : 0.35)
            // A photo that is only in iCloud takes a while.
            .overlay { if loading != nil { ProgressView().tint(Palette.primary) } }
    }

    private func adjust() {
        problem = nil
        guard let photo = app.settings.wholePhoto else { return problem = String(localized: "Couldn't open this picture.") }
        cropping = PhotoTask(photo: photo, crop: app.settings.photoCrop, isNew: false)
    }

    private func load() {
        guard let item = picked else { return }
        picked = nil
        problem = nil
        loading = Task {
            var photo: CGImage?
            if let data = await PhotoPicker.data(item) { photo = await Settings.readPhoto(data) }
            loading = nil
            guard !Task.isCancelled else { return }
            if let photo { cropping = PhotoTask(photo: photo) } else { problem = String(localized: "Couldn't open this picture.") }
        }
    }
}

/// Apple's picker by hand, because SwiftUI's does not say when it has closed.
private struct PhotoPicker: UIViewControllerRepresentable {
    /// Nil when it was canceled.
    let onPick: (NSItemProvider?) -> Void

    static func data(_ item: NSItemProvider) async -> Data? {
        await withCheckedContinuation { done in _ = item.loadDataRepresentation(for: .image) { data, _ in done.resume(returning: data) } }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: PHPickerViewController, context: Context) {}

    final class Coordinator: PHPickerViewControllerDelegate {
        let onPick: (NSItemProvider?) -> Void
        init(onPick: @escaping (NSItemProvider?) -> Void) { self.onPick = onPick }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) { onPick(results.first?.itemProvider) }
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
