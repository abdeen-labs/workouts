// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

struct CoachScreen: View {
    enum Page: Hashable { case chat(UUID), chats }

    @Environment(AppModel.self) private var app
    @State private var path: [Page] = []
    @State private var isSettingUp = false
    @State private var question = ""
    @FocusState private var isAsking: Bool

    private var coach: Coach { app.coach }

    var body: some View {
        NavigationStack(path: $path) {
            overview
                .swipeBack()
                .toolbarVisibility(.hidden, for: .navigationBar)
                .navigationDestination(for: Page.self) { page in
                    Group {
                        switch page {
                        case .chat(let id): ChatPage(id: id)
                        case .chats: ChatsPage { path.append(.chat($0)) }
                        }
                    }
                    .swipeBack()
                    .toolbarVisibility(.hidden, for: .navigationBar)
                }
        }
        .task { coach.open() }
        .onDisappear { app.isTyping = false }
        #if DEBUG
        .onAppear { if let page = DebugPages.coachPage(coach) { path = [page] } }
        #endif
    }

    private var overview: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 16) {
                        Text("Coach").type(30, .semibold, em: -0.02).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        if coach.isReady { ModelButton() }
                    }
                    .frame(minHeight: Metric.touch)
                    if coach.isReady { written } else { insights }
                    chats
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metric.margin)
                .padding(.top, 4)
                .padding(.bottom, 24)
                .contentShape(.rect)
                .onTapGesture { isAsking = false }
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .pullToRefresh(isOn: coach.isReady) { await coach.refresh() }
            Group {
                if coach.isReady { AskField(text: $question, isFocused: $isAsking, isBusy: false, send: start) } else { invitation }
            }
            .padding(.horizontal, Metric.margin)
        }
        .background(Palette.background)
        .sheet(isPresented: $isSettingUp, onDismiss: coach.open) { CoachSetupSheet() }
    }

    private func start() {
        guard let chat = coach.startChat(question) else { return }
        question = ""
        isAsking = false
        path.append(.chat(chat.id))
    }

    // MARK: With a key

    @ViewBuilder private var written: some View {
        if let review = coach.review {
            SectionLabel(String(localized: "Week of \(Format.dayAndMonth(review.week))")).padding(.top, 18).padding(.bottom, 4)
            Prose(review.review).padding(.top, 6)
            if !review.suggestions.isEmpty {
                SectionLabel(String(localized: "Next session")).padding(.top, 24).padding(.bottom, 4)
                ForEach(review.suggestions, id: \.self) { Note(title: $0.title, detail: $0.detail) }
            }
        } else if !coach.hasRecentTraining {
            Text("Your first review appears here once you have logged a workout.").type(17).lineSpacing(6).foregroundStyle(Palette.secondary).padding(.top, 18)
        } else if coach.isWriting {
            Text("Writing your review…").type(17).foregroundStyle(Palette.secondary).padding(.top, 18)
        } else if coach.reviewError == nil {
            Text("Pull down for a review of your week.").type(17).foregroundStyle(Palette.secondary).padding(.top, 18)
        }
        if let error = coach.reviewError {
            Text("\(error) Pull down to try again.").type(14).foregroundStyle(Palette.secondary).padding(.top, 16)
        }
    }

    // MARK: Chats

    /// The last few here, the rest one tap away. They can be read without a key too.
    private static let shown = 3

    @ViewBuilder private var chats: some View {
        if !coach.chats.isEmpty {
            SectionLabel(String(localized: "Chats")).padding(.top, 28).padding(.bottom, 4)
            ForEach(coach.chats.prefix(Self.shown)) { chat in
                ChatRow(chat: chat, title: chat.title, day: DayKey(chat.askedAt)) { path.append(.chat($0)) }
            }
            if coach.chats.count > Self.shown {
                Button { path.append(.chats) } label: {
                    SheetRow(title: String(localized: "All chats"), isQuiet: true) { RowValue(value: coach.chats.count.formatted()) }
                }
                .buttonStyle(.quiet)
            }
        }
    }

    // MARK: Without a key

    @ViewBuilder private var insights: some View {
        let insights = Insights.all(history: app.library.history, catalog: app.catalog, today: app.today, units: app.settings.units)
        SectionLabel(String(localized: "This week")).padding(.top, 18).padding(.bottom, 4)
        if insights.isEmpty {
            Text("Nothing stands out yet. Keep logging and what changes shows up here.").type(15).lineSpacing(4)
                .foregroundStyle(Palette.secondary).padding(.top, 10)
        }
        ForEach(insights) { Note(title: $0.title, detail: $0.detail) }
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(coach.providers.isEmpty ? "Add an API key for a written weekly review and questions. Your log is sent only to the provider you pick."
                 : "Choose a model for a written weekly review and questions.")
                .type(15).lineSpacing(5).foregroundStyle(Palette.secondary)
            Button(coach.providers.isEmpty ? "Add API key" : "Choose a model") { isSettingUp = true }.buttonStyle(.wide(.outline))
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

private extension View {
    @ViewBuilder func pullToRefresh(isOn: Bool, _ action: @escaping @Sendable () async -> Void) -> some View {
        if isOn { refreshable(action: action) } else { self }
    }
}
