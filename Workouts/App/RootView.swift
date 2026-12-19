import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app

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
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in app.refreshDay() }
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            Group {
                switch app.tab {
                case .today: TodayView()
                case .progress, .coach: Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            TabBar()
        }
    }
}

private struct TabBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            tab(.today, "Today", "calendar")
            tab(.progress, "Progress", "chart.xyaxis.line")
            tab(.coach, "Coach", "sparkles")
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 10)
        .hairline(.top)
        .background(Palette.background.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func tab(_ tab: AppTab, _ title: LocalizedStringKey, _ icon: String) -> some View {
        Button { app.tab = tab } label: {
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
