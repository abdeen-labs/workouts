// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The pages behind the rows of Settings. The Coach tab opens the Coach ones by themselves.
enum SettingsPage: Hashable {
    case units, body, exercises, importing, reminders, health, coach, provider, key(CoachProvider), model, sources, license(String)
    #if DEBUG
    case samples
    #endif
}

@MainActor @Observable
final class SettingsRoute {
    var path: [SettingsPage]
    /// The list of models is the page under the path.
    let startsAtModels: Bool
    /// Where choosing a model leads.
    let finish: (SettingsRoute) -> Void

    init(startsAtModels: Bool = false, finish: @escaping (SettingsRoute) -> Void) {
        path = []
        self.startsAtModels = startsAtModels
        self.finish = finish
    }

    /// After a key is saved. The pages it was entered on are done with, so Back skips them.
    func showModels() {
        let rest = path.filter { if case .key = $0 { false } else { $0 != .provider } }
        path = rest.last == .model || (rest.isEmpty && startsAtModels) ? rest : rest + [.model]
    }
}

struct SettingsStack<Root: View>: View {
    @Bindable var route: SettingsRoute
    @ViewBuilder let root: Root

    var body: some View {
        // Above the stack, not inset into it: pages do not see an inset from outside.
        VStack(spacing: 0) {
            SheetGrabber()
            NavigationStack(path: $route.path) {
                root
                    .swipeBack()
                    .toolbarVisibility(.hidden, for: .navigationBar)
                    .containerBackground(Palette.sheet, for: .navigation)
                    .navigationDestination(for: SettingsPage.self) { page in
                        Group {
                            switch page {
                            case .units: UnitsPage()
                            case .body: BodyPage()
                            case .exercises: OwnExercisesPage()
                            case .importing: ImportPage()
                            case .reminders: RemindersPage()
                            case .health: HealthPage()
                            case .coach: CoachPage()
                            case .provider: ProviderPage()
                            case .key(let provider): KeyPage(provider: provider)
                            case .model: ModelPage()
                            case .sources: SourcesPage()
                            case .license(let name): LicensePage(name: name)
                            #if DEBUG
                            case .samples: SampleDataPage()
                            #endif
                            }
                        }
                        .swipeBack()
                        .toolbarVisibility(.hidden, for: .navigationBar)
                        .containerBackground(Palette.sheet, for: .navigation)
                    }
            }
        }
        .environment(route)
        .sheetChrome()
    }
}

/// A page with a chevron, a title and its rows.
struct SettingsFrame<Content: View>: View {
    let title: String
    var canGoBack = true
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if canGoBack { BackButton { dismiss() } }
                Text(title).type(22, .semibold, em: -0.01).padding(.top, canGoBack ? 2 : 18).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.sheet)
        .foregroundStyle(Palette.primary)
    }
}

/// One of a few, with a check on the chosen one.
struct ChoiceRow: View {
    let title: String
    var detail: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).type(17, .medium)
                    if let detail { Text(detail).type(13).foregroundStyle(Palette.secondary) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if isOn { Icon("checkmark", size: 16) }
            }
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .hairline()
        }
        .buttonStyle(.quiet)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct Explanation: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View {
        Text(text).type(15).lineSpacing(4).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Units

extension WeightUnit {
    var title: String { self == .lb ? String(localized: "Pounds") : String(localized: "Kilograms") }
}

private struct UnitsPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        SettingsFrame(title: String(localized: "Units")) {
            SectionLabel(String(localized: "Weight")).padding(.top, 14).padding(.bottom, 4)
            ForEach(WeightUnit.allCases, id: \.self) { unit in
                ChoiceRow(title: unit.title, isOn: settings.units.weight == unit) { settings.units.weight = unit }
            }
            SectionLabel(String(localized: "Distance")).padding(.top, 26).padding(.bottom, 4)
            ChoiceRow(title: String(localized: "Miles"), isOn: settings.units.distance == .mi) { settings.units.distance = .mi }
            ChoiceRow(title: String(localized: "Kilometers"), isOn: settings.units.distance == .km) { settings.units.distance = .km }
            Explanation("Sets you've already logged will keep their original units.").padding(.top, 16)
        }
        .haptic(.pick, on: app.settings.units)
    }
}

// MARK: Body

private struct BodyPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings
        SettingsFrame(title: String(localized: "Body")) {
            ChoiceRow(title: Sex.male.title, isOn: settings.sex == .male) { settings.sex = .male }.padding(.top, 14)
            ChoiceRow(title: Sex.female.title, isOn: settings.sex == .female) { settings.sex = .female }
        }
        .haptic(.pick, on: settings.sex)
    }
}

extension Sex {
    var title: String {
        switch self {
        case .male: String(localized: "Male")
        case .female: String(localized: "Female")
        }
    }
}

// MARK: Reminders

private struct RemindersPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var isAsking = false
    /// Said only once it matters: something was turned on, or is on and does not come.
    @State private var hasTried = false
    /// Whose time is being set.
    @State private var picking: ReferenceWritableKeyPath<Settings, ReminderSetting>?

    var body: some View {
        let settings = app.settings, isOn = settings.workoutReminder.isOn || settings.streakReminder.isOn
        SettingsFrame(title: String(localized: "Reminders")) {
            if app.notificationsAreDenied, hasTried || isOn {
                Text("Notifications from Workouts are turned off in Settings.").type(15).lineSpacing(4).padding(.top, 14)
                Button("Open Settings") { openURL(URL(string: UIApplication.openNotificationSettingsURLString)!) }
                    .buttonStyle(.wide(.outline)).padding(.vertical, 16)
            }
            reminder("Planned workouts", \.workoutReminder)
            Explanation("Only if you haven't worked out yet that day.").padding(.top, 16)
            reminder("Streak", \.streakReminder).padding(.top, 28)
            Explanation("Only on a day that would end your streak.").padding(.top, 16)
        }
        .animation(.snappy, value: settings.workoutReminder.isOn)
        .animation(.snappy, value: settings.streakReminder.isOn)
        .animation(.snappy, value: app.notificationsAreDenied)
        .animation(.snappy, value: picking)
    }

    private func reminder(_ title: LocalizedStringKey, _ setting: ReferenceWritableKeyPath<Settings, ReminderSetting>) -> some View {
        let value = app.settings[keyPath: setting]
        return VStack(spacing: 0) {
            // Turning one on asks iOS for permission, so a second tap waits for the answer.
            Toggle(isOn: Binding { value.isOn } set: { isOn in
                guard !isAsking else { return }
                isAsking = true
                Task {
                    await app.setReminder(setting, isOn)
                    hasTried = true
                    isAsking = false
                }
            }) { Text(title).type(17, .medium) }
                .toggleStyle(PlainSwitch())
                .padding(.vertical, 8).frame(minHeight: 64).hairline()
            if value.isOn {
                Button { picking = picking == setting ? nil : setting } label: {
                    SheetRow(title: String(localized: "Time")) {
                        Text(Self.time(value.minute), format: .dateTime.hour().minute()).type(15, digits: true)
                            .foregroundStyle(picking == setting ? Palette.primary : Palette.secondary)
                    }
                }
                .buttonStyle(.quiet)
                if picking == setting {
                    DatePicker("Time", selection: Binding { Self.time(value.minute) } set: { app.settings[keyPath: setting].minute = Self.minute($0) },
                               displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity).hairline()
                }
            }
        }
    }

    /// On a day without a change of the clocks, so that every time exists.
    private static let day = DayKey(year: 2026, month: 1, day: 1)
    private static func time(_ minute: Int) -> Date { Calendar.current.startOfDay(for: day.date()) + Double(minute * 60) }
    private static func minute(_ time: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

// MARK: Apple Health

private struct HealthPage: View {
    @Environment(AppModel.self) private var app
    @State private var problem: String?
    @State private var heartProblem: String?
    @State private var weightProblem: String?
    @State private var nutritionProblem: String?
    @State private var isAsking = false

    var body: some View {
        let settings = app.settings
        SettingsFrame(title: String(localized: "Apple Health")) {
            toggle("Save workouts", settings.healthIsOn, $problem) { await app.setHealth($0) }
            Explanation("Finished workouts are saved with duration, distance, and calories. Without a heart rate monitor, calories are estimated from your body weight in Apple Health; if none is available, they aren't saved.")
                .padding(.top, 16)
            if let problem { Text(problem).type(15).lineSpacing(4).padding(.top, 16) }

            toggle("Track heart rate", settings.readsHeartRate, $heartProblem) { await app.setReadsHeartRate($0) }
                .padding(.top, 28)
            Explanation("During a workout, AirPods Pro 3 or another heart rate monitor connected to your iPhone measures your heart rate. It's saved with the workout.")
                .padding(.top, 16)
            if let heartProblem { Text(heartProblem).type(15).lineSpacing(4).padding(.top, 16) }

            toggle("Read body weight", settings.readsBodyWeight, $weightProblem) { await app.setReadsBodyWeight($0) }
                .padding(.top, 28)
            Group {
                if !settings.readsBodyWeight {
                    Explanation("Pull-ups, dips, push-ups and other bodyweight exercises count your body weight in the weight lifted.")
                } else if let weight = app.library.bodyWeights.newest {
                    Explanation("\(weight.text(settings.units.weight)), recorded \(Format.dayAndMonth(weight.day, today: app.today)). Bodyweight exercises count the weight of the day they were done.")
                } else {
                    Explanation("No body weight found in Apple Health. Add one in the Health app, or allow Workouts to read body weight there under Profile > Apps.")
                }
            }
            .padding(.top, 16)
            if let weightProblem { Text(weightProblem).type(15).lineSpacing(4).padding(.top, 16) }

            toggle("Show nutrition", settings.showsNutrition == true, $nutritionProblem) { await app.setShowsNutrition($0) }
                .padding(.top, 28)
            Group {
                if settings.showsNutrition == true, app.nutrition.isEmpty {
                    Explanation(NutritionView.nothing)
                } else {
                    Explanation("Progress shows your calories and macros from the last 7 days.")
                }
            }
            .padding(.top, 16)
            if let nutritionProblem { Text(nutritionProblem).type(15).lineSpacing(4).padding(.top, 16) }
        }
    }

    /// Turning one on asks iOS for permission, so a second tap waits for the answer.
    private func toggle(_ title: LocalizedStringKey, _ isOn: Bool, _ problem: Binding<String?>, _ change: @escaping (Bool) async -> String?) -> some View {
        Toggle(isOn: Binding { isOn } set: { isOn in
            guard !isAsking else { return }
            isAsking = true
            Task {
                problem.wrappedValue = await change(isOn)
                isAsking = false
            }
        }) { Text(title).type(17, .medium) }
            .toggleStyle(PlainSwitch())
            .padding(.vertical, 8).frame(minHeight: 64).hairline()
    }
}

// MARK: Sources

struct SourcesPage: View {
    @Environment(SettingsRoute.self) private var route
    @Environment(\.openURL) private var openURL

    /// What is built into the app, with its license text in the bundle under the same name.
    private static let packages = [
        ("AnyLanguageModel", "Hugging Face · Apache 2.0"), ("EventSource", "Mattt · MIT"), ("JSONSchema", "Mattt · MIT"),
        ("Swift Collections", "Apple · Apache 2.0"), ("Swift HTTP Types", "Apple · Apache 2.0"),
    ]

    var body: some View {
        SettingsFrame(title: String(localized: "Credits and licenses")) {
            Button { openURL(URL(string: "https://repdb.co")!) } label: { SheetRow(title: String(localized: "Exercise data by RepDB (repdb.co)")) { RowValue() } }
                .buttonStyle(.quiet)
            row("Workouts", String(localized: "© Abdeen Industries · Mozilla Public License 2.0"))
            row("Muscle heatmap", String(localized: "© 2026 Abdeen Industries · Mozilla Public License 2.0"))
            ForEach(Self.packages, id: \.0) { row($0.0, $0.1) }
        }
    }

    private func row(_ name: String, _ detail: String) -> some View {
        Button { route.path.append(.license(name)) } label: { SheetRow(title: name, detail: detail) { RowValue() } }.buttonStyle(.quiet)
    }
}

private struct LicensePage: View {
    let name: String

    var body: some View {
        SettingsFrame(title: name) {
            Text(text).type(13).lineSpacing(2).foregroundStyle(Palette.secondary).textSelection(.enabled)
        }
    }

    private var text: String {
        Bundle.main.url(forResource: "License \(name)", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}
