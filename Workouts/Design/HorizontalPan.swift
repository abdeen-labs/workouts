// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI
import UIKit

/// A sideways drag that leaves vertical scrolling alone. `accepts` is asked once, with the direction of the first
/// movement: true is leftward.
struct HorizontalPan: UIGestureRecognizerRepresentable {
    enum Phase { case changed(CGFloat), ended(translation: CGFloat, velocity: CGFloat), cancelled }
    var accepts: (_ isLeftward: Bool) -> Bool = { _ in true }
    let onChange: (Phase) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var accepts: (Bool) -> Bool = { _ in true }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y) && accepts(velocity.x < 0)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.accepts = accepts
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.accepts = accepts
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let x = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed: onChange(.changed(x))
        case .ended: onChange(.ended(translation: x, velocity: recognizer.velocity(in: recognizer.view).x))
        case .cancelled, .failed: onChange(.cancelled)
        default: break
        }
    }
}

/// Drag a row to the left to delete it.
struct SwipeToDelete: ViewModifier {
    var isEnabled = true
    /// The row comes back and waits for an answer.
    var asksFirst = false
    let label: LocalizedStringKey
    let onDelete: () -> Void
    @State private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .trailing) {
                if offset < 0 {
                    Text("Delete").type(15, .medium)
                        .foregroundStyle(offset < -90 ? Palette.primary : Palette.placeholder)
                        .lineLimit(1).fixedSize()
                        .opacity(min(1, -offset / 70))
                }
            }
            .gesture(HorizontalPan(accepts: { isEnabled && $0 }) { phase in
                switch phase {
                case .changed(let x): offset = min(0, x)
                case .ended(let x, let velocity) where x < -90 || velocity < -900:
                    if asksFirst {
                        withAnimation(.snappy(duration: 0.25)) { offset = 0 }
                        onDelete()
                        return
                    }
                    withAnimation(.snappy(duration: 0.2)) { offset = -600 } completion: {
                        onDelete()
                        offset = 0
                    }
                default: withAnimation(.snappy(duration: 0.25)) { offset = 0 }
                }
            })
            .accessibilityAction(named: Text(label)) { if isEnabled { onDelete() } }
    }
}

extension View {
    func swipeToDelete(_ label: LocalizedStringKey = "Delete", isEnabled: Bool = true, asksFirst: Bool = false, perform: @escaping () -> Void) -> some View {
        modifier(SwipeToDelete(isEnabled: isEnabled, asksFirst: asksFirst, label: label, onDelete: perform))
    }
}
