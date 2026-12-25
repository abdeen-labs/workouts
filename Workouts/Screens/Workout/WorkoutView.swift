// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The running workout. It covers the app until it is ended or discarded.
struct WorkoutView: View {
    private enum Sheet: Identifiable { case list, info(SessionExercise), end
        var id: String { switch self { case .list: "list"; case .info(let e): e.id.uuidString; case .end: "end" } }
    }

    /// Felt as one, because the last number of a set also opens the next one.
    private struct Entry: Equatable {
        let sets: Int
        let target: WorkoutController.Target?

        static func haptic(_ old: Entry, _ new: Entry) -> Haptic? {
            if new.sets > old.sets { return .log }
            return new.target != nil && new.target != old.target ? .key : nil
        }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var controller: WorkoutController
    @State private var sheet: Sheet?
    @State private var drag: CGFloat = 0
    @State private var width: CGFloat = 400
    @State private var isAdjusting = false
    /// Goes up each time a rest runs out with the app in front.
    @State private var restsOver = 0

    private var engine: SessionEngine { controller.engine }

    init(engine: SessionEngine) { _controller = State(initialValue: WorkoutController(engine: engine)) }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, Metric.margin)
            pages
            if controller.keypad != nil {
                KeypadTray(pad: controller.keypad, hint: controller.hint, action: controller.isLast ? "Done" : "Next",
                           press: controller.press, next: controller.next)
                    .transition(.move(edge: .bottom))
            } else {
                footer.padding(.horizontal, Metric.margin)
            }
        }
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(.snappy(duration: 0.22), value: controller.keypad == nil)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .list: ExerciseListSheet(engine: engine)
            case .info(let exercise): FormSheet(exercise: exercise, engine: engine)
            case .end: EndSheet(engine: engine)
            }
        }
        .task(id: engine.rest.endsAt) {
            guard let end = engine.rest.endsAt, end > app.now() else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSince(app.now())))
            // Not when coming back later to a rest that ended while away: the notification said so.
            if !Task.isCancelled, phase == .active, app.now().timeIntervalSince(end) < 2 { restsOver += 1 }
        }
        .haptic(.success, on: restsOver)
        .haptic(.pick, on: engine.session.currentExerciseID)
        .haptic(on: Entry(sets: engine.enteredSetCount, target: controller.target), Entry.haptic)
        .haptic(on: engine.runningClock?.row.id) { $1 == nil ? nil : .log }
        .onChange(of: phase) { if phase != .active { controller.close() } }
        .onChange(of: engine.session.currentExerciseID) { controller.leave(); isAdjusting = false }
    }

    // MARK: Top

    private var header: some View {
        VStack(spacing: 0) {
            HStack {
                TimelineView(.periodic(from: engine.session.startedAt, by: 1)) { _ in
                    HStack(spacing: 14) {
                        Text(Format.clock(Int(app.now().timeIntervalSince(engine.session.startedAt))))
                            .type(17, .medium, digits: true).foregroundStyle(Palette.secondary)
                            .accessibilityLabel(Text("Elapsed time"))
                            .accessibilityValue(Text(Format.clock(Int(app.now().timeIntervalSince(engine.session.startedAt)))))
                        Pulse(engine: engine, now: app.now())
                    }
                }
                Spacer()
                Button {
                    controller.close()
                    sheet = .end
                } label: {
                    Text("End").type(15, .semibold).padding(.horizontal, 18).frame(minHeight: Metric.touch)
                        .background(Capsule().strokeBorder(Palette.placeholder, lineWidth: 1.5))
                }
                .buttonStyle(.quiet)
            }
            Button {
                controller.close()
                sheet = .list
            } label: {
                HStack(spacing: 0) {
                    let index = engine.currentIndex
                    ForEach(Array(engine.exercises.enumerated()), id: \.element.id) { i, exercise in
                        // Those of a superset are close together.
                        let isJoined = i > 0 && exercise.superset != nil && exercise.superset == engine.exercises[i - 1].superset
                        Capsule().fill(i == index ? Palette.accent : i < index ? Palette.primary : Palette.upcoming)
                            .frame(height: 4)
                            .padding(.leading, i == 0 ? 0 : isJoined ? 2 : 6)
                    }
                }
                .padding(.top, 16).padding(.bottom, 20)
            }
            .buttonStyle(.quiet)
            .accessibilityLabel(Text("Exercise \(engine.currentIndex + 1) of \(engine.exercises.count), open list"))
        }
    }

    // MARK: Pages

    private var pages: some View {
        let index = engine.currentIndex
        return ZStack {
            ForEach(nearby, id: \.self) { i in
                let exercise = engine.exercises[i]
                ExercisePage(exercise: exercise, controller: controller) {
                    controller.close()
                    sheet = .info(exercise)
                }
                .frame(width: width)
                .offset(x: CGFloat(i - index) * width + drag)
                .id(exercise.id)
                .accessibilityHidden(i != index)
            }
        }
        .animation(.snappy(duration: 0.28), value: engine.session.currentExerciseID)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .clipped()
        .contentShape(.rect)
        .gesture(HorizontalPan { phase in
            switch phase {
            case .changed(let x):
                let atEdge = x > 0 ? index == 0 : index == engine.exercises.count - 1
                drag = atEdge ? x / 4 : x
            case .ended(let x, let velocity):
                let step = x < -width / 3 || velocity < -600 ? 1 : x > width / 3 || velocity > 600 ? -1 : 0
                go(by: step)
            case .cancelled: go(by: 0)
            }
        })
        .accessibilityScrollAction { edge in
            if edge == .trailing { go(by: 1) }
            if edge == .leading { go(by: -1) }
        }
    }

    /// The pages next to this one, and all of its superset, because the turn can pass to any of them.
    private var nearby: ClosedRange<Int> {
        let index = engine.currentIndex, superset = engine.current.superset
        let turns = superset == nil ? [index] : engine.exercises.indices.filter { engine.exercises[$0].superset == superset }
        return min(max(0, index - 1), turns[0])...max(min(engine.exercises.count - 1, index + 1), turns[turns.count - 1])
    }

    private func go(by step: Int) {
        let i = engine.currentIndex + step
        go(to: engine.exercises.indices.contains(i) ? engine.exercises[i] : engine.current)
    }

    private func go(to exercise: SessionExercise) {
        withAnimation(.snappy(duration: 0.28)) {
            drag = 0
            engine.show(exercise)
        }
    }

    // MARK: Bottom

    private var footer: some View {
        VStack(spacing: 0) {
            if engine.runningClock == nil {
                RestBar(engine: engine, isAdjusting: $isAdjusting).padding(.bottom, 12)
            }
            if let next = engine.next {
                Button { go(to: next) } label: {
                    HStack {
                        Text(engine.partner == nil ? "Next" : "Superset").type(15).foregroundStyle(Palette.secondary)
                        Spacer(minLength: 16)
                        HStack(spacing: 6) {
                            Text(engine.info(next)?.name ?? "").type(15, .medium).lineLimit(1)
                            Icon("chevron.right", size: 11).frame(width: 18).foregroundStyle(Palette.placeholder)
                        }
                    }
                    .frame(minHeight: 56)
                    .hairline(.top)
                }
                .buttonStyle(.quiet)
            }
        }
        .padding(.bottom, engine.next == nil ? 12 : 0)
    }
}
