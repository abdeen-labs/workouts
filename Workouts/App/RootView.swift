// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var scale

    var body: some View {
        ZStack {
            if let engine = app.engine {
                WorkoutView(engine: engine).id(engine.session.id).transition(.move(edge: .bottom))
            } else if let ending = app.ending {
                SummaryView(ending: ending).transition(.opacity)
            } else {
                tabs.transition(.opacity)
            }
        }
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .animation(.snappy(duration: 0.3), value: app.engine == nil)
        .animation(.snappy(duration: 0.3), value: app.ending == nil)
        .haptic(on: app.engine?.session.id) { $1 == nil ? nil : .log }
        .haptic(on: app.ending?.logged.id) { $1 == nil ? nil : .success }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in app.refreshDay() }
        .task(id: app.today) { await app.syncHealth() }
        .task { await BodyMapPictures.shared.follow(app, scale: scale) }
        .onOpenURL { url in
            switch WidgetLink(url) {
            case .today: app.showToday()
            case .progress: app.tab = .progress
            case nil: break
            }
        }
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            Group {
                switch app.tab {
                case .today: TodayView()
                case .progress: ProgressScreen()
                case .coach: CoachScreen()
                case .profile: ProfileScreen()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !app.isTyping { TabBar() }
        }
    }
}

private struct TabBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            tab(.today, "Today", "calendar")
            tab(.progress, "Progress", "chart.xyaxis.line")
            if app.settings.coachIsOn { tab(.coach, "Coach", "sparkles") }
            tab(.profile, "Profile", "person.crop.circle")
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 10)
        .background(Palette.background.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .haptic(.pick, on: app.tab)
    }

    private func tab(_ tab: AppTab, _ title: LocalizedStringKey, _ icon: String) -> some View {
        // Today is also the way back from another day.
        Button { if tab == .today, app.tab == .today { app.showToday() } else { app.tab = tab } } label: {
            VStack(spacing: 4) {
                Icon(icon, size: 22).frame(height: 24)
                Text(title).type(11, .medium)
            }
            .frame(maxWidth: .infinity, minHeight: Metric.touch)
        }
        .buttonStyle(.quiet)
        .foregroundStyle(app.tab == tab ? Palette.primary : Palette.placeholder)
        .accessibilityAddTraits(app.tab == tab ? .isSelected : [])
    }
}
