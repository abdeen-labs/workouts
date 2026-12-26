// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import PhotosUI
import SwiftUI

/// Who trains here and what it has earned: the level, the goals of the week, what comes next, and the trophies.
struct ProfileScreen: View {
    @Environment(AppModel.self) private var app
    @State private var path: [ProgressPage] = []
    @State private var showsSettings = false
    @FocusState private var isNaming: Bool

    private static let shown = 6

    var body: some View {
        NavigationStack(path: $path) {
            profile
                .swipeBack()
                .toolbarVisibility(.hidden, for: .navigationBar)
                .progressPages()
        }
        .sheet(isPresented: $showsSettings) { SettingsSheet() }
        .onChange(of: isNaming) { app.isTyping = isNaming }
        .onDisappear { app.isTyping = false }
        #if DEBUG
        .onAppear { if let id = UserDefaults.standard.string(forKey: "exercise") { path = [DebugPages.page(id)] } }
        #endif
    }

    private var profile: some View {
        @Bindable var settings = app.settings
        let rewards = app.library.rewards, level = rewards.level, log = app.library.dayLog
        let trophies = rewards.collection, next = app.library.nextTrophies(3, units: settings.units)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    ProfilePhoto()
                    TextField("Name", text: $settings.name, prompt: Text("Name").foregroundStyle(Palette.placeholder))
                        .type(22, .semibold, em: -0.01)
                        .multilineTextAlignment(.center)
                        .textContentType(.name)
                        .submitLabel(.done)
                        .focused($isNaming)
                        .frame(minHeight: Metric.touch)
                        .padding(.top, 6)
                    let number = Text("Level \(level.number)").fontWeight(.semibold).foregroundStyle(Palette.primary)
                    let left = Text("\(level.left.formatted()) XP to level \(level.number + 1)").foregroundStyle(Palette.secondary)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { number; left }
                        VStack(spacing: 2) { number; left }
                    }
                    .type(15, digits: true)
                    .accessibilityElement(children: .combine)
                }
                .frame(maxWidth: .infinity)
                .overlay(alignment: .topTrailing) {
                    Button { showsSettings = true } label: {
                        Icon("gearshape", size: 20).frame(width: Metric.touch, height: Metric.touch).background(Palette.control, in: .circle)
                    }
                    .buttonStyle(.quiet)
                    .accessibilityLabel(Text("Settings"))
                }
                .padding(.top, 12)
                HStack(alignment: .top, spacing: 0) {
                    let streak = log.currentStreak(), count = app.library.history.sessions.count
                    Stat(value: streak.formatted(), label: String(localized: "day streak"), alignment: .center)
                    Stat(value: log.bestStreak().formatted(), label: String(localized: "best streak"), alignment: .center)
                    Stat(value: count.formatted(), label: count == 1 ? String(localized: "workout") : String(localized: "workouts"), alignment: .center)
                }
                .padding(.top, 24)
                SectionLabel(String(localized: "This week's goals")).padding(.top, 30).padding(.bottom, 4)
                ForEach(rewards.goals) { WeekGoalRow(goal: $0) }
                if !next.isEmpty {
                    SectionLabel(String(localized: "Next trophies")).padding(.top, 30).padding(.bottom, 4)
                    ForEach(next) { StandingRow(standing: $0, title: $0.track.subject.name ?? $0.track.title, showsNext: true) }
                }
                if !trophies.isEmpty {
                    SectionLabel(String(localized: "Trophies · \(trophies.count)")).padding(.top, 30).padding(.bottom, 14)
                    TrophyGrid(trophies: Array(trophies.prefix(Self.shown))) { trophy, cell in
                        NavigationLink(value: ProgressPage.trophy(trophy.track)) { cell }.buttonStyle(.quiet)
                    }
                    NavigationLink(value: ProgressPage.trophies) {
                        SheetRow(title: String(localized: "All trophies"), minHeight: 52) { RowValue() }
                    }
                    .buttonStyle(.quiet)
                    .padding(.top, 12)
                }
                Explanation("A set is \(Rewards.XP.set) XP, a workout \(Rewards.XP.workout), a new best or a goal of the week \(Rewards.XP.best), and a trophy \(Rewards.XP.trophy).")
                    .padding(.top, 28)
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background.ignoresSafeArea().onTapGesture { isNaming = false })
    }
}

extension Library {
    /// Lifts that were not done for this long are not suggested.
    private static var recentDays: Int { 30 }

    /// The trophies that are closest, of what was done lately.
    func nextTrophies(_ count: Int, units: UnitPreference) -> [Standing] {
        let recent = Set(history.sessions.filter { $0.day.days(until: today) <= Self.recentDays }.flatMap { $0.exercises.map(\.exerciseID) })
        let done = history.recentExerciseIDs.filter(recent.contains).compactMap { catalog[$0] }
        let groups = Set(done.flatMap(Track.Subject.groups(of:)))
        let lifts = done.compactMap(Lift.init).reduce(into: [Lift]()) { if !$0.contains($1) { $0.append($1) } }
        return rewards.closest(count, among: lifts.map(Track.Subject.lift) + Track.Subject.groups.filter(groups.contains), units: units)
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
        LevelAvatar(size: 128, level: app.library.rewards.level, width: 5)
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

/// The photo in a ring that fills up to the next level.
struct LevelAvatar: View {
    let size: CGFloat
    let level: Level
    var width: CGFloat = 3

    var body: some View {
        Avatar(size: size - 4 * width).padding(2 * width).overlay { ProgressRing(fraction: level.fraction, width: width) }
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
