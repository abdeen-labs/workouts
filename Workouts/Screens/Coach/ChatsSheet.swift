// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Every chat, the one asked last first.
struct ChatsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let coach = app.coach
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                Text("Chats").type(22, .semibold, em: -0.01).padding(.top, 18).accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 6)
                ForEach(coach.chats) { chat in
                    ChatCard(chat: chat, title: chat.title, excerpt: excerpt(of: chat), askedAt: chat.askedAt, isOpen: chat.id == coach.current) {
                        coach.current = chat.id
                        dismiss()
                    }
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .sheetStyle([.fraction(0.7), .large])
        .onChange(of: coach.chats.isEmpty) { if coach.chats.isEmpty { dismiss() } }
    }

    /// What the Coach said last, also while it is still saying it.
    private func excerpt(of chat: Chat) -> String {
        if let arriving = app.coach.arriving[chat.id] { return arriving.text.isEmpty ? String(localized: "Thinking…") : Prose.plain(arriving.text) }
        guard let last = chat.exchanges.last else { return "" }
        return last.answer.isEmpty ? last.problem ?? "" : Prose.plain(last.answer)
    }
}

private struct ChatCard: View {
    let chat: Chat
    /// Copied like the rest, so a card on its way out does not read a deleted chat.
    let title: String
    let excerpt: String
    let askedAt: Date
    let isOpen: Bool
    let open: () -> Void
    @Environment(AppModel.self) private var app
    @State private var renaming: ChatTask?
    @State private var isDeleting = false

    private static let radius: CGFloat = 22

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        // The open chat is white, like the selected day.
        let quiet = isOpen ? Palette.background.opacity(0.65) : Palette.secondary
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title).type(18, .semibold, em: -0.01).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Format.moment(askedAt, today: app.today)).type(13, digits: true).foregroundStyle(quiet)
                }
                if !excerpt.isEmpty { Text(excerpt).type(15, digits: true).lineSpacing(3).lineLimit(2).foregroundStyle(quiet) }
            }
            .foregroundStyle(isOpen ? Palette.background : Palette.primary)
            .multilineTextAlignment(.leading)
            .padding(18)
            .background(isOpen ? Palette.primary : Palette.control, in: shape)
            .contentShape(shape)
            .contentShape(.contextMenuPreview, shape)
        }
        .buttonStyle(.quiet)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .contextMenu {
            Button("Rename", systemImage: "pencil") { renaming = ChatTask(chat) }
            Button("Delete", systemImage: "trash", role: .destructive) { isDeleting = true }
        }
        .swipeToDelete("Delete chat", radius: Self.radius, isAsking: $isDeleting) { withAnimation(.snappy) { app.coach.delete(chat) } }
        .renames($renaming)
    }
}

// MARK: Renaming and deleting

/// The chat a question is about. The title is copied, so nothing reads it from a deleted chat.
struct ChatTask {
    let chat: Chat
    let title: String
    @MainActor init(_ chat: Chat) { self.chat = chat; title = chat.title }
}

extension View {
    func renames(_ task: Binding<ChatTask?>) -> some View { modifier(RenameQuestion(task: task)) }
    func deletes(_ task: Binding<ChatTask?>) -> some View { modifier(DeleteQuestion(task: task)) }
}

private struct RenameQuestion: ViewModifier {
    @Binding var task: ChatTask?
    @State private var name = ""
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .alert("Rename chat", isPresented: Binding { task != nil } set: { if !$0 { task = nil } }, presenting: task) { task in
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") { app.coach.rename(task.chat, to: name) }
            }
            .onChange(of: task?.title) { if let task { name = task.title } }
    }
}

private struct DeleteQuestion: ViewModifier {
    @Binding var task: ChatTask?
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.alert("Delete this chat?", isPresented: Binding { task != nil } set: { if !$0 { task = nil } }, presenting: task) { task in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { withAnimation(.snappy) { app.coach.delete(task.chat) } }
        } message: { Text($0.title) }
    }
}
