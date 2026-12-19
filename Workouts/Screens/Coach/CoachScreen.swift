// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

struct CoachScreen: View {
    @Environment(AppModel.self) private var app
    @State private var isSettingUp = false
    @State private var question = ""
    @FocusState private var isAsking: Bool

    private var coach: Coach { app.coach }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Coach").type(30, .semibold, em: -0.02).accessibilityAddTraits(.isHeader)
                        if coach.isReady { written } else { insights }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Metric.margin)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    .contentShape(.rect)
                    .onTapGesture { isAsking = false }
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .pullToRefresh(isOn: coach.isReady) { await coach.refresh() }
                .onChange(of: coach.exchanges.last) {
                    if let id = coach.exchanges.last?.id { withAnimation(.snappy) { proxy.scrollTo(id, anchor: .top) } }
                }
            }
            Group { if coach.isReady { askField } else { invitation } }.padding(.horizontal, Metric.margin)
        }
        .background(Palette.background)
        .task { coach.open() }
        .onChange(of: isAsking) { app.isTyping = isAsking }
        .onDisappear { app.isTyping = false }
        .sheet(isPresented: $isSettingUp, onDismiss: coach.open) { CoachSetupSheet() }
    }

    // MARK: With a key

    @ViewBuilder private var written: some View {
        if let review = coach.review {
            SectionLabel(String(localized: "Week of \(Format.dayAndMonth(review.week))")).padding(.top, 22).padding(.bottom, 4)
            Prose(review.review).padding(.top, 6)
            if !review.suggestions.isEmpty {
                SectionLabel(String(localized: "Next session")).padding(.top, 24).padding(.bottom, 4)
                ForEach(review.suggestions, id: \.self) { Note(title: $0.title, detail: $0.detail) }
            }
        } else if !coach.hasRecentTraining {
            Text("Your first review appears here once you have logged a workout.").type(17).lineSpacing(6).foregroundStyle(Palette.secondary).padding(.top, 22)
        } else if coach.isWriting {
            Text("Writing your review…").type(17).foregroundStyle(Palette.secondary).padding(.top, 22)
        } else if coach.reviewError == nil {
            Text("Pull down for a review of your week.").type(17).foregroundStyle(Palette.secondary).padding(.top, 22)
        }
        if let error = coach.reviewError {
            Text("\(error) Pull down to try again.").type(14).foregroundStyle(Palette.secondary).padding(.top, 16)
        }
        ForEach(coach.exchanges) { exchange in
            VStack(alignment: .leading, spacing: 8) {
                Text(exchange.question).type(16, .medium)
                if !exchange.answer.isEmpty { Prose(exchange.answer) }
                if let error = exchange.error {
                    Text(error).type(14).foregroundStyle(Palette.secondary)
                } else if exchange.answer.isEmpty, exchange.isAnswering {
                    Text("Thinking…").type(17).foregroundStyle(Palette.secondary)
                }
            }
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                // The suggestions above already end in a line.
                if exchange.id != coach.exchanges.first?.id { Color.clear.frame(height: 0).hairline(.top) }
            }
            .id(exchange.id)
        }
    }

    private var askField: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Ask about your training", text: $question, prompt: Text("Ask about your training").foregroundStyle(Palette.placeholder), axis: .vertical)
                    .type(16)
                    .lineLimit(1...4)
                    .focused($isAsking)
                    .padding(.vertical, 14)
                    .frame(minHeight: 52)
                let canSend = !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !coach.isAnswering
                Button(action: send) {
                    Icon("arrow.up", size: 16).fontWeight(.semibold).foregroundStyle(Palette.background)
                        .frame(width: 40, height: 40).background(Palette.primary, in: .circle)
                        .frame(width: Metric.touch, height: 52)
                }
                .buttonStyle(.quiet)
                .disabled(!canSend)
                .accessibilityLabel(Text("Send"))
            }
            .padding(.leading, 18).padding(.trailing, 4)
            .background(Palette.sheet, in: .rect(cornerRadius: 26, style: .continuous))
            Text("AI can make mistakes.").type(11).foregroundStyle(Palette.footnote).padding(.top, 10).padding(.bottom, 12)
        }
    }

    private func send() {
        coach.ask(question)
        question = ""
        isAsking = false
    }

    // MARK: Without a key

    @ViewBuilder private var insights: some View {
        let insights = Insights.all(history: app.library.history, catalog: app.catalog, today: app.today, units: app.settings.units)
        SectionLabel(String(localized: "This week")).padding(.top, 22).padding(.bottom, 4)
        if insights.isEmpty {
            Text("Nothing stands out yet. Keep logging and what changes shows up here.").type(15).lineSpacing(4)
                .foregroundStyle(Palette.secondary).padding(.top, 10)
        }
        ForEach(insights) { Note(title: $0.title, detail: $0.detail) }
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add an API key for a written weekly review and questions. Your log is sent only to the provider you pick.")
                .type(15).lineSpacing(5).foregroundStyle(Palette.secondary)
            Button(coach.provider == nil ? "Add API key" : "Choose a model") { isSettingUp = true }.buttonStyle(.wide(.outline))
        }
        .padding(.top, 12).padding(.bottom, 16)
    }
}

/// A title and a line under it, between hairlines.
private struct Note: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).type(16, .medium)
            Text(detail).type(14, digits: true).lineSpacing(3).foregroundStyle(Palette.secondary)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hairline()
        .accessibilityElement(children: .combine)
    }
}

/// What a model wrote. Bold and italic are shown as such if it uses them anyway.
private struct Prose: View {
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

private extension View {
    @ViewBuilder func pullToRefresh(isOn: Bool, _ action: @escaping @Sendable () async -> Void) -> some View {
        if isOn { refreshable(action: action) } else { self }
    }
}
