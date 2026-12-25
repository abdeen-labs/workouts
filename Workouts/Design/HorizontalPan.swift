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
    /// Where the finger is, from the view's left edge.
    var follow: ((CGFloat) -> Void)?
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
        if let follow, recognizer.state == .began || recognizer.state == .changed { follow(context.converter.localLocation.x) }
        switch recognizer.state {
        case .began, .changed: onChange(.changed(x))
        case .ended: onChange(.ended(translation: x, velocity: recognizer.velocity(in: recognizer.view).x))
        case .cancelled, .failed: onChange(.cancelled)
        default: break
        }
    }
}
