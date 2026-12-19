// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Every chat, the one asked last first.
struct ChatsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Chats").type(22, .semibold, em: -0.01).padding(.top, 18).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
                ForEach(app.coach.chats) { chat in
                    ChatRow(chat: chat, title: chat.title, day: DayKey(chat.askedAt)) {
                        app.coach.current = chat.id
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
        .onChange(of: app.coach.chats.isEmpty) { if app.coach.chats.isEmpty { dismiss() } }
    }
}

private struct ChatRow: View {
    let chat: Chat
    /// Copied, so a row on its way out does not read a deleted chat.
    let title: String
    let day: DayKey
    let open: () -> Void
    @Environment(AppModel.self) private var app
    @State private var renaming: ChatTask?
    @State private var deleting: ChatTask?

    var body: some View {
        Button(action: open) {
            SheetRow(title: title, detail: day.days(until: app.today) < 2 ? Format.relativeDay(day, today: app.today) : Format.dayAndMonth(day))
        }
        .buttonStyle(.quiet)
        .contextMenu {
            Button("Rename", systemImage: "pencil") { renaming = ChatTask(chat) }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = ChatTask(chat) }
        }
        .swipeToDelete("Delete chat", asksFirst: true) { deleting = ChatTask(chat) }
        .renames($renaming)
        .deletes($deleting)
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
        content.confirmationDialog("Delete this chat?", isPresented: Binding { task != nil } set: { if !$0 { task = nil } },
                                   titleVisibility: .visible, presenting: task) { task in
            Button("Delete chat", role: .destructive) { withAnimation(.snappy) { app.coach.delete(task.chat) } }
        } message: { Text($0.title) }
    }
}
