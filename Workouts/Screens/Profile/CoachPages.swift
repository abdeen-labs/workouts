// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Opened from the Coach tab: provider, key, model, then back to the tab.
struct CoachSetupSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var route: SettingsRoute?
    /// Decided once, so going back does not land on another first page.
    @State private var needsOnlyModel = false

    var body: some View {
        Group {
            if let route {
                SettingsStack(route: route) {
                    if needsOnlyModel { ModelPage(canGoBack: false) } else { ProviderPage(canGoBack: false) }
                }
            }
        }
        .onAppear {
            guard route == nil else { return }
            needsOnlyModel = app.coach.provider != nil
            route = SettingsRoute { _ in dismiss() }
        }
    }
}

/// Profile's page once there is a key.
struct CoachPage: View {
    @Environment(AppModel.self) private var app
    @Environment(SettingsRoute.self) private var route
    @State private var isRemoving = false

    var body: some View {
        SettingsFrame(title: String(localized: "Coach")) {
            if let provider = app.coach.provider {
                row(String(localized: "Provider"), provider.name, .provider)
                row(String(localized: "API key"), String(localized: "Saved"), .key(provider))
                row(String(localized: "Model"), app.coach.model?.name ?? String(localized: "Choose"), .model)
                Button { isRemoving = true } label: {
                    Text("Remove API key").type(17, .medium).foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                }
                .buttonStyle(.quiet)
                .confirmationDialog("Remove the API key?", isPresented: $isRemoving, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) {
                        app.coach.removeKey()
                        route.path = []
                    }
                } message: { Text("The saved review goes too.") }
            }
        }
    }

    private func row(_ title: String, _ value: String, _ page: SettingsPage) -> some View {
        Button { route.path.append(page) } label: { SheetRow(title: title) { RowValue(value: value) } }.buttonStyle(.quiet)
    }
}

struct ProviderPage: View {
    var canGoBack = true
    @Environment(AppModel.self) private var app
    @Environment(SettingsRoute.self) private var route

    var body: some View {
        SettingsFrame(title: String(localized: "Provider"), canGoBack: canGoBack) {
            Explanation("Pick whose model writes your reviews. You use your own API key and pay them directly.").padding(.bottom, 14)
            ForEach(CoachProvider.allCases) { provider in
                Button { route.path.append(.key(provider)) } label: {
                    SheetRow(title: provider.name) { RowValue(value: provider == app.coach.provider ? String(localized: "Key saved") : nil) }
                }
                .buttonStyle(.quiet)
            }
        }
    }
}

struct KeyPage: View {
    let provider: CoachProvider
    @Environment(AppModel.self) private var app
    @Environment(SettingsRoute.self) private var route
    @State private var text = ""
    @State private var problem: String?
    @State private var isChecking = false
    @FocusState private var isFocused: Bool

    var body: some View {
        SettingsFrame(title: String(localized: "\(provider.name) API key")) {
            SecureField("API key", text: $text, prompt: Text("Paste your key").foregroundStyle(Palette.placeholder))
                .type(16)
                .textContentType(.none)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($isFocused)
                .onSubmit(save)
                .accessibilityLabel(Text("API key"))
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(Palette.control, in: .rect(cornerRadius: 14, style: .continuous))
                .padding(.top, 8)
            if let problem { Text(problem).type(15).lineSpacing(4).padding(.top, 12) }
            Explanation("You can make one at \(provider.keyPage). It is kept in this iPhone's Keychain.").padding(.top, 16)
            Explanation("When you use the Coach, a summary of your last four weeks of training and the questions you ask go to \(provider.name). Nothing else is sent, and nothing goes anywhere else.")
                .padding(.top, 10)
            Button(isChecking ? "Checking…" : "Save", action: save).buttonStyle(.wide)
                .disabled(isChecking || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.top, 26)
        }
        .onAppear { isFocused = true }
        .onChange(of: text) { problem = nil }
    }

    private func save() {
        guard !isChecking, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isChecking = true
        isFocused = false
        Task {
            do {
                _ = try await app.coach.useKey(text, for: provider)
                text = ""
                // The key is done with, so Back from the model skips it.
                route.path = route.path.filter { if case .key = $0 { false } else { $0 != .provider } } + [.model]
            } catch { problem = error.localizedDescription }
            isChecking = false
        }
    }
}

struct ModelPage: View {
    var canGoBack = true
    @Environment(AppModel.self) private var app
    @Environment(SettingsRoute.self) private var route
    @State private var models: [CoachModel]?
    @State private var problem: String?

    var body: some View {
        SettingsFrame(title: String(localized: "Model"), canGoBack: canGoBack) {
            if let models {
                LazyVStack(spacing: 0) {
                    ForEach(models) { model in
                        ChoiceRow(title: model.name, detail: model.id == model.name ? nil : model.id, isOn: model.id == app.coach.model?.id) {
                            app.coach.choose(model)
                            route.finish(route)
                        }
                    }
                }
            } else if let problem {
                Explanation("\(problem)").padding(.top, 8)
                Button("Try again") { Task { await load() } }.buttonStyle(.wide(.outline)).padding(.top, 20)
            } else {
                Explanation("Asking which models your key can use…").padding(.top, 8)
            }
        }
        .task { await load() }
    }

    private func load() async {
        problem = nil
        do { models = try await app.coach.models() } catch is CancellationError {} catch { problem = error.localizedDescription }
    }
}
