// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import PhotosUI
import SwiftUI

/// Takes a list of exercises, typed, pasted or on screenshots, and hands back the workouts the Coach's model found in it.
struct ImportSheet: View {
    let onMake: ([WorkoutDraft]) -> Void

    private struct Picture: Identifiable { let id = UUID(); let data: Data; let thumbnail: UIImage }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var picks: [PhotosPickerItem] = []
    @State private var pictures: [Picture] = []
    @State private var work: Task<Void, Never>?
    @State private var problem: String?
    @FocusState private var isTyping: Bool

    private var isEmpty: Bool { pictures.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("From a list or screenshot").type(22, .semibold, em: -0.01).padding(.top, 18).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                    TextField("Exercises", text: $text,
                              prompt: Text("Paste a list of exercises, or describe the workout you want").foregroundStyle(Palette.placeholder), axis: .vertical)
                        .type(16)
                        .lineSpacing(4)
                        .lineLimit(6...14)
                        .focused($isTyping)
                        .padding(16)
                        .background(Palette.control, in: .rect(cornerRadius: 20, style: .continuous))
                        .contentShape(.rect)
                        .onTapGesture { isTyping = true }
                    PhotosPicker(selection: $picks, maxSelectionCount: 5, matching: .images) {
                        PickerLabel()
                    }
                    .buttonStyle(.quiet)
                    if !pictures.isEmpty {
                        ScrollView(.horizontal) { HStack(spacing: 10) { ForEach(pictures) { thumbnail($0) } } }.scrollIndicators(.hidden)
                    }
                    if let problem { Text(problem).type(14).foregroundStyle(Palette.secondary).padding(.top, 4) }
                }
                .padding(.horizontal, Metric.margin)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 4) {
                Button(work == nil ? "Make workout" : "Making your workout…", action: make).buttonStyle(.wide).disabled(isEmpty || work != nil)
                ModelButton()
            }
            .padding(.horizontal, Metric.margin)
            .padding(.top, 8)
        }
        .sheetStyle()
        .haptic(on: problem) { $1 == nil ? nil : .failure }
        .onChange(of: picks) { load() }
        .onDisappear { work?.cancel() }
    }

    private func thumbnail(_ picture: Picture) -> some View {
        Color.clear
            .frame(width: 84, height: 112)
            .overlay { Image(uiImage: picture.thumbnail).resizable().scaledToFill() }
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(Text("Screenshot"))
            .overlay(alignment: .topTrailing) {
                Button { pictures.removeAll { $0.id == picture.id } } label: {
                    Icon("xmark.circle.fill", size: 20).symbolRenderingMode(.palette).foregroundStyle(Palette.background, Palette.primary)
                        .padding(6).frame(width: Metric.touch, height: Metric.touch, alignment: .topTrailing)
                }
                .buttonStyle(.quiet)
                .accessibilityLabel(Text("Remove screenshot"))
            }
    }

    private func load() {
        guard !picks.isEmpty else { return }
        let new = picks
        picks = []
        problem = nil
        Task {
            for item in new {
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
                      let small = await image.byPreparingThumbnail(ofSize: CGSize(width: 336, height: 336 * image.size.height / max(image.size.width, 1)))
                else {
                    problem = String(localized: "Couldn't open this picture.")
                    continue
                }
                pictures.append(Picture(data: data, thumbnail: small))
            }
        }
    }

    private func make() {
        isTyping = false
        problem = nil
        work = Task {
            do {
                let drafts = try await app.coach.workouts(typed: text, pictures: pictures.map(\.data))
                guard !Task.isCancelled else { return }
                onMake(drafts)
                dismiss()
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
            work = nil
        }
    }
}

/// On its own, because the photo picker builds its label away from the main actor.
private struct PickerLabel: View {
    var body: some View {
        HStack(spacing: 10) {
            Icon("photo", size: 18).frame(width: 20)
            Text("Add screenshots").type(16, .medium)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(Palette.control, in: .rect(cornerRadius: 20, style: .continuous))
    }
}
