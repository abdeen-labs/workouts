// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// What was said on this page, the Coach's review first. A question that was just asked goes to the top and its answer
/// grows below it.
struct Conversation<Opening: View>: View {
    let chat: UUID?
    let exchanges: [Exchange]
    /// The answer being written, if there is one.
    let arriving: Coach.Arriving?
    /// The question asked since the page was opened.
    let asked: UUID?
    /// A chat that was going on opens at its end.
    let opensAtEnd: Bool
    let askAgain: (() -> Void)?
    let tapped: () -> Void
    @ViewBuilder let opening: Opening
    @State private var height: CGFloat = 0

    var body: some View {
        // Only worth saying when the models changed along the way.
        let showsModel = Set(exchanges.map(\.model)).count > 1
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    opening
                    ForEach(exchanges) { exchange in
                        let isLast = exchange.id == exchanges.last?.id
                        ExchangeView(chat: chat, exchange: exchange, arriving: arriving?.exchange == exchange.id ? arriving?.text : nil, showsModel: showsModel,
                                     askAgain: isLast ? askAgain : nil)
                            .frame(minHeight: isLast && asked == exchange.id ? height : nil, alignment: .top)
                            .id(exchange.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metric.margin)
                .contentShape(.rect)
                .onTapGesture(perform: tapped)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(opensAtEnd ? .bottom : .top, for: .initialOffset)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .onChange(of: asked) { if let asked { withAnimation(.snappy) { proxy.scrollTo(asked, anchor: .top) } } }
            // The keyboard is still closing then, so there is more room a moment later.
            .onChange(of: height) { if let asked, arriving != nil { proxy.scrollTo(asked, anchor: .top) } }
        }
    }
}

/// The review of a week, as the Coach's first words.
struct ReviewView: View {
    let review: SavedReview
    @Environment(AppModel.self) private var app

    var body: some View {
        SectionLabel(String(localized: "Week of \(Format.dayAndMonth(review.week, today: app.today))")).padding(.top, 18)
        // A model that writes more than it was asked to gets smaller type.
        Prose(review.review, size: review.review.count > 260 ? 17 : 21).padding(.top, 10)
        if !review.suggestions.isEmpty {
            SectionLabel(String(localized: "Next session")).padding(.top, 28).padding(.bottom, 12)
            VStack(alignment: .leading, spacing: 18) { ForEach(review.suggestions, id: \.self) { Note(title: $0.title, detail: $0.detail) } }
                .padding(20)
                .background(Palette.sheet, in: .rect(cornerRadius: WorkoutFace.radius, style: .continuous))
        }
    }
}

/// A title and a line under it.
struct Note: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).type(16, .medium)
            Text(detail).type(14, digits: true).lineSpacing(3).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct ExchangeView: View {
    let chat: UUID?
    let exchange: Exchange
    /// The answer so far while it is being written. Nil once it is saved.
    let arriving: String?
    let showsModel: Bool
    let askAgain: (() -> Void)?
    /// Nothing new came for a moment: the model is thinking or using a tool.
    @State private var isQuiet = false

    var body: some View {
        let answer = arriving ?? exchange.answer
        VStack(alignment: .leading, spacing: 18) {
            Text(exchange.question).type(16).lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Palette.sheet, in: .rect(cornerRadius: 20, style: .continuous))
                .padding(.leading, 48)
                .frame(maxWidth: .infinity, alignment: .trailing)
            // Above the words, so nothing moves while they are still being written.
            if let chat, !exchange.changes.isEmpty { ChangeCards(changes: exchange.changes, chat: chat) }
            if !answer.isEmpty { Prose(answer) }
            if arriving != nil {
                if answer.isEmpty || isQuiet { Text("Thinking…").type(17).foregroundStyle(Palette.secondary) }
            } else {
                if showsModel { Text(exchange.model).type(12).foregroundStyle(Palette.footnote) }
                if exchange.isUnanswered {
                    Text(exchange.problem ?? String(localized: "The reply didn't finish.")).type(14).foregroundStyle(Palette.secondary)
                    if let askAgain {
                        Button(action: askAgain) { Text("Try again").type(15, .medium).frame(minHeight: Metric.touch) }.buttonStyle(.quiet).padding(.top, -14)
                    }
                }
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: exchange.changes.count)
        .task(id: arriving) {
            isQuiet = false
            guard arriving != nil, (try? await Task.sleep(for: .seconds(1.2))) != nil else { return }
            isQuiet = true
        }
    }
}

/// The model that answers next. Opens the list of every model there is a key for.
struct ModelButton: View {
    @Environment(AppModel.self) private var app
    @State private var isChoosing = false

    var body: some View {
        Button { isChoosing = true } label: {
            HStack(spacing: 6) {
                Text(app.coach.choice?.model.name ?? String(localized: "Choose a model")).type(13, .medium).lineLimit(1).truncationMode(.middle)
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
                TextField("Ask a question or plan a workout", text: $text, prompt: Text("Ask a question or plan a workout").foregroundStyle(Palette.placeholder), axis: .vertical)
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
                .buttonStyle(.quiet(.press))
                .disabled(!canSend)
                .opacity(canSend ? 1 : 0.35)
                .accessibilityLabel(Text("Send"))
            }
            .padding(.leading, 18).padding(.trailing, 4)
            .background(Palette.sheet, in: .rect(cornerRadius: 26, style: .continuous))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    ModelButton()
                    Spacer(minLength: 0)
                    warning
                }
                VStack(spacing: 0) {
                    ModelButton()
                    warning.padding(.bottom, 8)
                }
            }
            .padding(.horizontal, 18)
        }
        .onChange(of: isFocused.wrappedValue) { app.isTyping = isFocused.wrappedValue }
    }

    private var canSend: Bool { !isBusy && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var warning: some View { Text("AI can make mistakes.").type(11).foregroundStyle(Palette.footnote) }
}

/// What a model wrote. Bold and italic are shown as such if it uses them anyway.
struct Prose: View {
    let paragraphs: [AttributedString]
    let size: CGFloat

    init(_ text: String, size: CGFloat = 17) {
        paragraphs = text.split(separator: "\n\n").map { Self.styled($0.trimmingCharacters(in: .newlines)) }
        self.size = size
    }

    private static func styled(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    /// The words alone, in one paragraph.
    static func plain(_ text: String) -> String {
        String(styled(text).characters).split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { ForEach(Array(paragraphs.enumerated()), id: \.offset) { Text($1).type(size, digits: true).lineSpacing(6) } }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            // A link the model made up is not followed.
            .environment(\.openURL, OpenURLAction { _ in .discarded })
    }
}
