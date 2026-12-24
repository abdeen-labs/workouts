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

/// Profile's page. Off leaves only the switch.
struct CoachPage: View {
    @Environment(AppModel.self) private var app
    @Environment(SettingsRoute.self) private var route
    @State private var isAsking = false
    @State private var weight: BodyMass?
    @State private var hasLooked = false
    @State private var nutrition: Nutrition?

    var body: some View {
        let coach = app.coach, isOn = app.settings.coachIsOn
        SettingsFrame(title: String(localized: "Coach")) {
            toggle("Use the Coach", Binding { isOn } set: { isOn in withAnimation(.snappy) { app.setCoach(isOn) } })
            if isOn {
                if !coach.providers.isEmpty {
                    row(String(localized: "Model"), coach.choice?.model.name ?? String(localized: "Choose"), .model)
                }
                row(String(localized: "API keys"), coach.providers.isEmpty ? String(localized: "Add") : coach.providers.map(\.name).formatted(.list(type: .and, width: .narrow)), .provider)
                if !coach.providers.isEmpty {
                    bodyWeight
                    meals.padding(.top, 28)
                }
            } else if !coach.providers.isEmpty || !coach.chats.isEmpty {
                Explanation("Your API keys and chats are kept.").padding(.top, 16)
            }
        }
        .task(id: app.settings.sendsBodyWeight) {
            weight = await coach.bodyWeight()
            hasLooked = true
        }
        .task(id: app.settings.sendsNutrition) { nutrition = await coach.nutrition() }
    }

    @ViewBuilder private var bodyWeight: some View {
        let sends = app.settings.sendsBodyWeight
        toggle("Send body weight", sending(sends, app.setSendsBodyWeight))
        Group {
            if !sends {
                Explanation("Reads your body weight from Apple Health and includes it with your training log.")
            } else if let weight {
                Explanation("\(weight.text(app.settings.units.weight)), recorded \(Format.dayAndMonth(weight.day, today: app.today)) in Apple Health.")
            } else if hasLooked {
                Explanation("No body weight found in Apple Health. Add a measurement in the Health app, or allow Workouts to read body weight under Profile > Apps.")
            }
        }
        .padding(.top, 16)
    }

    private var meals: some View {
        VStack(alignment: .leading, spacing: 16) {
            toggle("Send nutrition", sending(app.settings.sendsNutrition, app.setSendsNutrition))
            if !app.settings.sendsNutrition {
                Explanation("Reads your last 7 days of calories and macros from Apple Health and includes them with your training log.")
            } else if let average = nutrition?.average {
                Explanation("\(Format.daily(average)) in Apple Health, over the last 7 days.")
            } else if nutrition != nil {
                Explanation(NutritionView.nothing)
            }
        }
    }

    /// Turning one on asks iOS for permission, so a second tap waits for the answer.
    private func sending(_ isOn: Bool, _ change: @escaping (Bool) async -> Void) -> Binding<Bool> {
        Binding { isOn } set: { isOn in
            guard !isAsking else { return }
            isAsking = true
            Task {
                await change(isOn)
                isAsking = false
            }
        }
    }

    private func toggle(_ title: LocalizedStringKey, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).type(17, .medium) }
            .toggleStyle(PlainSwitch())
            .padding(.vertical, 8).frame(minHeight: 64).hairline()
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
            SecureField("API key", text: $text, prompt: Text(isSaved ? "Paste a new key to replace the current one" : "Paste your API key").foregroundStyle(Palette.placeholder))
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
            Explanation("You can create a key at \(provider.keyPage). It's stored in your iPhone's Keychain.").padding(.top, 16)
            Explanation("\(provider.name) receives a summary of your last 4 weeks of training, your saved workouts, and the current chat. When you chat, the Coach can also look up older training.")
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
                .confirmationDialog("Remove API key?", isPresented: $isRemoving, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) {
                        app.coach.removeKey(for: provider)
                        dismiss()
                    }
                } message: {
                    Text(app.coach.providers.count > 1 ? "Your saved chats won't be deleted." : "Your saved chats will stay, but the current weekly review will be cleared.")
                }
            }
        }
        .haptic(on: problem) { $1 == nil ? nil : .failure }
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
        .haptic(.pick, on: app.coach.choice)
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
                Explanation("Loading models…").padding(.top, 8)
            }
        }
        .task { await load() }
    }

    private func load() async {
        problem = nil
        do { try await app.coach.loadModels(provider) } catch is CancellationError {} catch { problem = error.localizedDescription }
    }
}
