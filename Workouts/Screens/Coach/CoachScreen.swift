// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// One conversation with the Coach. A new one begins with its review of the week, the older ones are one tap away.
struct CoachScreen: View {
    @Environment(AppModel.self) private var app
    @State private var question = ""
    @State private var asked: UUID?
    /// Changes when another chat is shown. One that was started here goes on where it is.
    @State private var page = UUID()
    @State private var started: UUID?
    @State private var isBrowsing = false
    @State private var isSettingUp = false
    @FocusState private var isAsking: Bool

    /// Whether an answer is on its way in the chat on screen.
    private struct Writing: Equatable { let chat: UUID?; let isOn: Bool }

    private var coach: Coach { app.coach }

    var body: some View {
        let chat = coach.currentChat
        let insights = chat == nil && !coach.isReady
            ? Insights.all(history: app.library.history, catalog: app.catalog, today: app.today, units: app.settings.units) : []
        VStack(spacing: 0) {
            header(chat)
            if chat == nil, !coach.isReady, insights.isEmpty {
                let hasKey = !coach.providers.isEmpty
                Message(title: hasKey ? "No model chosen" : "No API key yet", detail: hasKey ? nil : "Add one to get weekly reviews, ask questions, and have your workouts made and planned.") { setUpButton }
                    .padding(.horizontal, Metric.margin).padding(.bottom, 16)
            } else {
                conversation(chat, insights)
                Group {
                    if coach.isReady {
                        AskField(text: $question, isFocused: $isAsking, isBusy: chat.map { coach.arriving[$0.id] != nil } ?? false) { ask(in: chat) }
                    } else {
                        invitation(isNew: chat == nil)
                    }
                }
                .padding(.horizontal, Metric.margin)
            }
        }
        .background(Palette.background)
        .haptic(on: Writing(chat: chat?.id, isOn: chat.map { coach.arriving[$0.id] != nil } ?? false)) { old, new in
            guard old.chat == new.chat, old.isOn, !new.isOn else { return nil }
            return chat?.exchanges.last?.isUnanswered == true ? .failure : .drop
        }
        .sheet(isPresented: $isBrowsing) { ChatsSheet() }
        .sheet(isPresented: $isSettingUp, onDismiss: { if coach.current == nil { coach.open() } }) { CoachSetupSheet() }
        .task {
            coach.open()
            #if DEBUG
            if let page = DebugPages.coachPage {
                coach.current = coach.chats.first?.id
                isBrowsing = page == "chats"
            }
            #endif
        }
        .onChange(of: coach.current) {
            guard coach.current == nil || coach.current != started else { return }
            page = UUID()
            started = nil
            asked = nil
        }
        .onDisappear { app.isTyping = false }
    }

    private func header(_ chat: Chat?) -> some View {
        HStack(spacing: 8) {
            if let chat {
                ChatTitle(chat: chat, title: chat.title)
            } else {
                Text("Coach").type(30, .semibold, em: -0.02).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            if chat != nil { button("square.and.pencil", "New chat") { coach.current = nil } }
            if !coach.chats.isEmpty { button("clock", "Chats") { isBrowsing = true } }
        }
        .frame(minHeight: Metric.touch)
        .padding(.horizontal, Metric.margin)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private func button(_ icon: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Icon(icon, size: 18).frame(width: Metric.touch, height: Metric.touch).background(Palette.sheet, in: .circle)
        }
        .buttonStyle(.quiet)
        .accessibilityLabel(Text(label))
    }

    // MARK: The conversation

    private func conversation(_ chat: Chat?, _ insights: [Insight]) -> some View {
        Conversation(chat: chat?.id, exchanges: chat?.exchanges ?? [], arriving: chat.flatMap { coach.arriving[$0.id] }, asked: asked,
                     opensAtEnd: chat != nil && chat?.id != started, askAgain: chat.flatMap { chat in coach.isReady ? { askAgain(in: chat) } : nil },
                     tapped: { isAsking = false }) {
            let review = chat == nil ? coach.isReady ? coach.review : nil : chat?.opening
            if chat == nil || review != nil {
                VStack(alignment: .leading, spacing: 0) { opening(review, insights, isNew: chat == nil) }.padding(.bottom, 24)
            }
        }
        // Not taken away when the chat starts, because the page would jump.
        .pullToRefresh(isOn: coach.isReady && (chat == nil || chat?.id == started)) { if coach.current == nil { await coach.refresh() } }
        .id(page)
    }

    @ViewBuilder private func opening(_ review: SavedReview?, _ insights: [Insight], isNew: Bool) -> some View {
        if let review {
            ReviewView(review: review)
        } else if isNew {
            if coach.isReady {
                waiting
            } else {
                SectionLabel(String(localized: "This week")).padding(.top, 18).padding(.bottom, 12)
                InsightCards(insights: insights)
            }
        }
        if isNew, coach.isReady, let error = coach.reviewError {
            Text("\(error) Pull down to try again.").type(14).foregroundStyle(Palette.secondary).padding(.top, 16)
        }
    }

    @ViewBuilder private var waiting: some View {
        Group {
            if !coach.hasRecentTraining {
                Text("Your first weekly review will appear here after you log a workout.").lineSpacing(6)
            } else if coach.isWriting {
                Text("Writing your review…")
            } else if coach.reviewError == nil {
                Text("Pull down to generate your weekly review.")
            }
        }
        .type(17).foregroundStyle(Palette.secondary).padding(.top, 18)
    }

    private func invitation(isNew: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if isNew, coach.providers.isEmpty {
                Text("Add an API key to get weekly reviews, ask questions, and have your workouts made and planned.")
                    .type(15).lineSpacing(5).foregroundStyle(Palette.secondary)
            }
            setUpButton
        }
        .padding(.top, 12).padding(.bottom, 16)
    }

    private var setUpButton: some View {
        Button(coach.providers.isEmpty ? "Add API key" : "Choose a model") { isSettingUp = true }.buttonStyle(.wide(.outline))
    }

    // MARK: Asking

    private func ask(in chat: Chat?) {
        if let chat {
            coach.ask(question, in: chat)
            asked = chat.exchanges.last?.id
        } else {
            guard let chat = coach.startChat(question) else { return }
            started = chat.id
            asked = chat.exchanges.last?.id
        }
        question = ""
        isAsking = false
    }

    private func askAgain(in chat: Chat) {
        coach.askAgain(in: chat)
        asked = chat.exchanges.last?.id
    }
}

/// The name of the chat on screen. A tap renames or deletes it.
private struct ChatTitle: View {
    let chat: Chat
    /// Copied, so it can fade out after the chat is deleted.
    let title: String
    @State private var renaming: ChatTask?
    @State private var deleting: ChatTask?

    var body: some View {
        Menu {
            Button("Rename", systemImage: "pencil") { renaming = ChatTask(chat) }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = ChatTask(chat) }
        } label: {
            HStack(spacing: 6) {
                Text(title).type(17, .semibold).lineLimit(1)
                Icon("chevron.down", size: 10).foregroundStyle(Palette.secondary)
            }
            .frame(minHeight: Metric.touch)
            .contentShape(.rect)
        }
        .foregroundStyle(Palette.primary)
        .accessibilityAddTraits(.isHeader)
        .renames($renaming)
        .deletes($deleting)
    }
}

private extension View {
    @ViewBuilder func pullToRefresh(isOn: Bool, _ action: @escaping @MainActor () async -> Void) -> some View {
        if isOn { refreshable { await action() } } else { self }
    }
}
