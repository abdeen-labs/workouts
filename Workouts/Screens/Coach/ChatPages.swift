// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// One chat: what was asked and answered, and a field to go on.
struct ChatPage: View {
    let id: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var isSettingUp = false
    @State private var renaming: ChatTask?
    @State private var deleting: ChatTask?
    /// The question asked since the page was opened. It goes to the top and the answer grows below it.
    @State private var asked: UUID?
    @State private var height: CGFloat = 0
    @FocusState private var isAsking: Bool

    private var coach: Coach { app.coach }
    private var chat: Chat? { coach.chats.first { $0.id == id } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                BackButton { dismiss() }
                // Until it is renamed, the first question says the same.
                if let chat, chat.title != chat.exchanges.first.map({ Chat.title(for: $0.question) }) {
                    Text(chat.title).type(16, .semibold).lineLimit(1).accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 12)
                if coach.isReady { ModelButton().layoutPriority(1) }
                if let chat { menu(chat) }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.top, 4)
            if let chat {
                conversation(chat)
                Group {
                    if coach.isReady {
                        AskField(text: $question, isFocused: $isAsking, isBusy: coach.arriving[id] != nil) { ask(in: chat) }
                    } else {
                        Button(coach.providers.isEmpty ? "Add API key" : "Choose a model") { isSettingUp = true }
                            .buttonStyle(.wide(.outline)).padding(.top, 12).padding(.bottom, 16)
                    }
                }
                .padding(.horizontal, Metric.margin)
            } else {
                Spacer()
            }
        }
        .background(Palette.background)
        .sheet(isPresented: $isSettingUp) { CoachSetupSheet() }
    }

    private func menu(_ chat: Chat) -> some View {
        Menu {
            Button("Rename", systemImage: "pencil") { renaming = ChatTask(chat) }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = ChatTask(chat) }
        } label: {
            Icon("ellipsis", size: 18).foregroundStyle(Palette.secondary).frame(width: Metric.touch, height: Metric.touch).contentShape(.rect)
        }
        .accessibilityLabel(Text("More"))
        .padding(.trailing, -13)
        .renames($renaming)
        .deletes($deleting) { dismiss() }
    }

    private func conversation(_ chat: Chat) -> some View {
        let exchanges = chat.exchanges, arriving = coach.arriving[id]
        // Only worth saying when the models changed along the way.
        let showsModel = Set(exchanges.map(\.model)).count > 1
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(exchanges) { exchange in
                        let isArriving = arriving?.exchange == exchange.id, isLast = exchange.id == exchanges.last?.id
                        ExchangeView(exchange: exchange, arriving: isArriving ? arriving?.text : nil, showsModel: showsModel,
                                     askAgain: isLast && coach.isReady ? { askAgain(in: chat) } : nil)
                            .frame(minHeight: isLast && asked == exchange.id && exchanges.count > 1 ? height : nil, alignment: .top)
                            .id(exchange.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metric.margin)
                .contentShape(.rect)
                .onTapGesture { isAsking = false }
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .onChange(of: asked) { if let asked { withAnimation(.snappy) { proxy.scrollTo(asked, anchor: .top) } } }
            // The keyboard is still closing then, so there is more room a moment later.
            .onChange(of: height) { if let asked, coach.arriving[id] != nil { proxy.scrollTo(asked, anchor: .top) } }
        }
    }

    private func ask(in chat: Chat) {
        coach.ask(question, in: chat)
        question = ""
        isAsking = false
        asked = chat.exchanges.last?.id
    }

    private func askAgain(in chat: Chat) {
        coach.askAgain(in: chat)
        asked = chat.exchanges.last?.id
    }
}

private struct ExchangeView: View {
    let exchange: Exchange
    /// The answer so far while it is being written. Nil once it is saved.
    let arriving: String?
    let showsModel: Bool
    let askAgain: (() -> Void)?

    var body: some View {
        let answer = arriving ?? exchange.answer
        VStack(alignment: .leading, spacing: 14) {
            Text(exchange.question).type(16).lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Palette.sheet, in: .rect(cornerRadius: 20, style: .continuous))
                .padding(.leading, 48)
                .frame(maxWidth: .infinity, alignment: .trailing)
            if !answer.isEmpty { Prose(answer) }
            if arriving != nil {
                if answer.isEmpty { Text("Thinking…").type(17).foregroundStyle(Palette.secondary) }
            } else {
                if showsModel { Text(exchange.model).type(12).foregroundStyle(Palette.footnote) }
                if exchange.isUnanswered {
                    Text(exchange.problem ?? String(localized: "The app was closed before the answer arrived.")).type(14).foregroundStyle(Palette.secondary)
                    if let askAgain {
                        Button(action: askAgain) { Text("Try again").type(15, .medium).frame(minHeight: Metric.touch) }.buttonStyle(.quiet).padding(.top, -14)
                    }
                }
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Every chat, the one asked last first.
struct ChatsPage: View {
    let open: (UUID) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                BackButton { dismiss() }
                Text("Chats").type(30, .semibold, em: -0.02).padding(.top, 2).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
                ForEach(app.coach.chats) { chat in ChatRow(chat: chat, title: chat.title, day: DayKey(chat.askedAt), open: open) }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        .onChange(of: app.coach.chats.isEmpty) { if app.coach.chats.isEmpty { dismiss() } }
    }
}

struct ChatRow: View {
    let chat: Chat
    /// Copied, so a row on its way out does not read a deleted chat.
    let title: String
    let day: DayKey
    let open: (UUID) -> Void
    @Environment(AppModel.self) private var app
    @State private var renaming: ChatTask?
    @State private var deleting: ChatTask?

    var body: some View {
        Button { open(chat.id) } label: {
            SheetRow(title: title, detail: day.days(until: app.today) < 2 ? Format.relativeDay(day, today: app.today) : Format.dayAndMonth(day)) { RowValue() }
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

private extension View {
    func renames(_ task: Binding<ChatTask?>) -> some View { modifier(RenameQuestion(task: task)) }
    func deletes(_ task: Binding<ChatTask?>, then: @escaping () -> Void = {}) -> some View { modifier(DeleteQuestion(task: task, then: then)) }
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
    let then: () -> Void
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.confirmationDialog("Delete this chat?", isPresented: Binding { task != nil } set: { if !$0 { task = nil } },
                                   titleVisibility: .visible, presenting: task) { task in
            Button("Delete chat", role: .destructive) {
                then()
                withAnimation(.snappy) { app.coach.delete(task.chat) }
            }
        } message: { Text($0.title) }
    }
}

// MARK: Pieces

/// The model that answers next. Opens the list of every model there is a key for.
struct ModelButton: View {
    @Environment(AppModel.self) private var app
    @State private var isChoosing = false

    var body: some View {
        Button { isChoosing = true } label: {
            HStack(spacing: 6) {
                Text(app.coach.choice?.model.name ?? String(localized: "Choose a model")).type(14, .medium).lineLimit(1).truncationMode(.middle)
                Icon("chevron.down", size: 10)
            }
            .foregroundStyle(Palette.secondary)
            .frame(minHeight: Metric.touch)
        }
        .buttonStyle(.quiet)
        .accessibilityLabel(Text("Model"))
        .accessibilityValue(Text(app.coach.choice?.model.name ?? ""))
        .sheet(isPresented: $isChoosing) { CoachSetupSheet() }
    }
}

struct AskField: View {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    let isBusy: Bool
    let send: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Ask about your training", text: $text, prompt: Text("Ask about your training").foregroundStyle(Palette.placeholder), axis: .vertical)
                    .type(16)
                    .lineLimit(1...4)
                    .focused(isFocused)
                    .padding(.vertical, 14)
                    .frame(minHeight: 52)
                Button(action: send) {
                    Icon("arrow.up", size: 16).fontWeight(.semibold).foregroundStyle(Palette.background)
                        .frame(width: 40, height: 40).background(Palette.primary, in: .circle)
                        .frame(width: Metric.touch, height: 52)
                }
                .buttonStyle(.quiet)
                .disabled(isBusy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(Text("Send"))
            }
            .padding(.leading, 18).padding(.trailing, 4)
            .background(Palette.sheet, in: .rect(cornerRadius: 26, style: .continuous))
            Text("AI can make mistakes.").type(11).foregroundStyle(Palette.footnote).padding(.top, 10).padding(.bottom, 12)
        }
        .onChange(of: isFocused.wrappedValue) { app.isTyping = isFocused.wrappedValue }
    }
}

/// What a model wrote. Bold and italic are shown as such if it uses them anyway.
struct Prose: View {
    let text: AttributedString

    init(_ text: String) {
        self.text = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    var body: some View {
        Text(text).type(17, digits: true).lineSpacing(5).frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            // A link the model made up is not followed.
            .environment(\.openURL, OpenURLAction { _ in .discarded })
    }
}
