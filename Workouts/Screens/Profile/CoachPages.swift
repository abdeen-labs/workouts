// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Opened from the Coach tab: the models, or a key first when there is none. Then back to the tab.
struct CoachSetupSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// Made once, so going back does not land on another first page.
    @State private var route: SettingsRoute?

    var body: some View {
        Group {
            if let route {
                SettingsStack(route: route) {
                    if route.startsAtModels { ModelPage(canGoBack: false) } else { ProviderPage(canGoBack: false) }
                }
            }
        }
        .onAppear { if route == nil { route = SettingsRoute(startsAtModels: !app.coach.providers.isEmpty) { _ in dismiss() } } }
    }
}

/// Profile's page once there is a key.
struct CoachPage: View {
    @Environment(AppModel.self) private var app
    @Environment(SettingsRoute.self) private var route
    @State private var isAsking = false
    @State private var weight: BodyMass?
    @State private var hasLooked = false

    var body: some View {
        let coach = app.coach, sends = app.settings.sendsBodyWeight
        SettingsFrame(title: String(localized: "Coach")) {
            if !coach.providers.isEmpty {
                row(String(localized: "Model"), coach.choice?.model.name ?? String(localized: "Choose"), .model)
            }
            row(String(localized: "API keys"), coach.providers.isEmpty ? String(localized: "Add") : coach.providers.map(\.name).formatted(.list(type: .and, width: .narrow)), .provider)
            Toggle(isOn: Binding { sends } set: { isOn in
                guard !isAsking else { return }
                isAsking = true
                Task {
                    await app.setSendsBodyWeight(isOn)
                    isAsking = false
                }
            }) { Text("Send body weight").type(17, .medium) }
                .toggleStyle(PlainSwitch())
                .padding(.vertical, 8).frame(minHeight: 64).hairline()
            Group {
                if !sends {
                    Explanation("Lets the Coach see your lifts in relation to your weight. It is read from Apple Health and goes to your model's provider with your log.")
                } else if let weight {
                    Explanation("\(weight.text(app.settings.units.weight)), from \(Format.dayAndMonth(weight.day)) in Apple Health, is sent with your log.")
                } else if hasLooked {
                    Explanation("Nothing is sent: Workouts finds no body weight in Apple Health. Add one in the Health app, or allow Workouts to read it there under your profile and Apps.")
                }
            }
            .padding(.top, 16)
        }
        .task(id: sends) {
            weight = await coach.bodyWeight()
            hasLooked = true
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
        SettingsFrame(title: String(localized: "API keys"), canGoBack: canGoBack) {
            Explanation("Add a key for each provider you want to use, then pick any of their models. You pay them directly.").padding(.bottom, 14)
            ForEach(CoachProvider.allCases) { provider in
                Button { route.path.append(.key(provider)) } label: {
                    SheetRow(title: provider.name) { RowValue(value: app.coach.providers.contains(provider) ? String(localized: "Key saved") : nil) }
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
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var problem: String?
    @State private var isChecking = false
    @State private var isRemoving = false
    @FocusState private var isFocused: Bool

    private var isSaved: Bool { app.coach.providers.contains(provider) }

    var body: some View {
        SettingsFrame(title: String(localized: "\(provider.name) API key")) {
            SecureField("API key", text: $text, prompt: Text(isSaved ? "Paste a new key to replace yours" : "Paste your key").foregroundStyle(Palette.placeholder))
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
            Explanation("While one of \(provider.name)'s models is chosen, it gets a summary of your last four weeks of training, the chat you are asking in and, if you turn that on, your body weight. Nothing else is sent, and nothing goes anywhere else.")
                .padding(.top, 10)
            Button(isChecking ? "Checking…" : "Save", action: save).buttonStyle(.wide)
                .disabled(isChecking || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.top, 26)
            if isSaved {
                Button { isRemoving = true } label: {
                    Text("Remove API key").type(16, .medium).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, minHeight: 54)
                }
                .buttonStyle(.quiet)
                .padding(.top, 6)
                .confirmationDialog("Remove the API key?", isPresented: $isRemoving, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) {
                        app.coach.removeKey(for: provider)
                        dismiss()
                    }
                } message: {
                    Text(app.coach.providers.count > 1 ? "Your chats stay." : "Your chats stay. The weekly review goes.")
                }
            }
        }
        .onAppear { isFocused = !isSaved }
        .onChange(of: text) { problem = nil }
    }

    private func save() {
        guard !isChecking, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isChecking = true
        isFocused = false
        Task {
            do {
                try await app.coach.useKey(text, for: provider)
                text = ""
                route.showModels()
            } catch { problem = error.localizedDescription }
            isChecking = false
        }
    }
}

/// Every model of every provider there is a key for.
struct ModelPage: View {
    var canGoBack = true
    @Environment(AppModel.self) private var app
    @Environment(SettingsRoute.self) private var route

    var body: some View {
        let providers = app.coach.providers
        SettingsFrame(title: String(localized: "Model"), canGoBack: canGoBack) {
            ForEach(providers) { ProviderModels(provider: $0) }
            if providers.count < CoachProvider.allCases.count {
                Button { route.path.append(.provider) } label: {
                    SheetRow(icon: "plus", title: providers.isEmpty ? String(localized: "Add API key") : String(localized: "Add another API key"), isQuiet: true)
                }
                .buttonStyle(.quiet)
                .padding(.top, 12)
            }
        }
    }
}

private struct ProviderModels: View {
    let provider: CoachProvider
    @Environment(AppModel.self) private var app
    @Environment(SettingsRoute.self) private var route
    @State private var problem: String?

    var body: some View {
        let coach = app.coach
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(provider.name).padding(.top, 18).padding(.bottom, 4)
            if let models = coach.lists[provider] {
                LazyVStack(spacing: 0) {
                    ForEach(models) { model in
                        ChoiceRow(title: model.name, detail: model.id == model.name ? nil : model.id,
                                  isOn: coach.choice?.provider == provider && coach.choice?.model.id == model.id) {
                            coach.choose(model, from: provider)
                            route.finish(route)
                        }
                    }
                }
            } else if let problem {
                Explanation("\(problem)").padding(.top, 8)
                Button { Task { await load() } } label: { Text("Try again").type(15, .medium).frame(minHeight: Metric.touch) }.buttonStyle(.quiet)
            } else {
                Explanation("Asking which models your key can use…").padding(.top, 8)
            }
        }
        .task { await load() }
    }

    private func load() async {
        problem = nil
        do { try await app.coach.loadModels(provider) } catch is CancellationError {} catch { problem = error.localizedDescription }
    }
}
