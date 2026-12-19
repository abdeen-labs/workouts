// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import ImageIO
import SwiftUI

/// The moving picture of an exercise: the animation when the art has one, otherwise its two poses cross-fading.
struct ExerciseArtView: View {
    let exercise: Exercise
    @Environment(AppModel.self) private var app

    var body: some View {
        if let art = app.media.art(for: exercise) {
            ZStack {
                switch art {
                case .animation(let url): AnimatedImage(url: url)
                case .stills(let urls): CrossFade(urls: urls)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 232)
            .background(Palette.mediaBox)
            .clipShape(.rect(cornerRadius: 20, style: .continuous))
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(Text("How \(exercise.name) looks"))
        }
    }
}

private struct CrossFade: View {
    let urls: [URL]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var images: [UIImage] = []
    @State private var backdrop: Color?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || images.count < 2)) { context in
            // Holds each pose, then takes a third of a second to become the other.
            let beat = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4)
            let peak = reduceMotion || images.count < 2 ? 0 : beat < 1.2 ? min(1, max(0, (beat - 0.85) / 0.35)) : 1 - min(1, max(0, (beat - 2.05) / 0.35))
            ZStack {
                if let first = images.first { Image(uiImage: first).resizable().scaledToFit() }
                if images.count > 1 { Image(uiImage: images[1]).resizable().scaledToFit().opacity(peak) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backdrop)
        .task(id: urls) {
            (images, backdrop) = await Task.detached {
                let images = urls.compactMap { UIImage(contentsOfFile: $0.path)?.preparingForDisplay() }
                return (images, images.first?.cgImage.flatMap(Self.edgeColor))
            }.value
        }
    }

    /// A picture with a background of its own gives its color to the box around it. Nil for a cut-out figure.
    nonisolated private static func edgeColor(_ image: CGImage) -> Color? {
        guard let edge = image.cropping(to: CGRect(x: 0, y: image.height / 2, width: 1, height: 1)) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { bytes in
            CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(edge, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        guard pixel[3] == 255 else { return nil }
        return Color(red: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255, blue: Double(pixel[2]) / 255)
    }
}

/// Plays an animated WebP with ImageIO, which decodes one frame at a time instead of keeping them all.
private struct AnimatedImage: View {
    let url: URL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frame: CGImage?

    var body: some View {
        ZStack {
            if let frame { Image(decorative: frame, scale: 1).resizable().scaledToFill() }
        }
        .frame(width: 270, height: 270)
        .task(id: url) {
            for await next in Self.frames(url, still: reduceMotion) { frame = next }
        }
    }

    private static func frames(_ url: URL, still: Bool) -> AsyncStream<CGImage> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let player = Player()
            continuation.onTermination = { _ in player.stop() }
            let options = still ? [kCGImageAnimationLoopCount: 1] as CFDictionary : nil
            CGAnimateImageAtURLWithBlock(url as CFURL, options) { _, image, stop in
                continuation.yield(image)
                if still || player.isStopped { stop.pointee = true }
            }
        }
    }

    private final class Player: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped = false
        var isStopped: Bool { lock.withLock { stopped } }
        func stop() { lock.withLock { stopped = true } }
    }
}
