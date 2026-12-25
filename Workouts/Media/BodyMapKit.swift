// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import CoreGraphics
import Foundation
import ImageIO
import Synchronization

/// The muscle heatmap in `MuscleHeatmap/`: for each figure and side a body, and one transparent picture per muscle layer
/// for its left and its right. All pictures of a side have the same size and line up.
struct BodyMapKit: Sendable {
    enum Side: String, Decodable, Sendable { case front, back }

    private struct Manifest: Decodable, Sendable {
        struct Muscle: Decodable { let layers: [String]; let view: Side }
        struct View: Decodable {
            struct Layer: Decodable {
                struct File: Decodable { let file: String }
                let L: File, R: File
                /// Under other muscles, so it is drawn on top of them to be seen at all.
                let deep: Bool?
            }
            let path: String, base: String, layers: [String: Layer]
        }
        let canvas: [CGFloat]
        let muscles: [String: Muscle]
        let aliases: [String: [String]]
        let figures: [String: [String: View]]
    }

    private let folder: URL
    private let manifest: Manifest

    init?(folder: URL) {
        guard let data = try? Data(contentsOf: folder.appending(path: "manifest.json")),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return nil }
        self.folder = folder
        self.manifest = manifest
    }

    /// Width over height of one side.
    var aspect: CGFloat { manifest.canvas[0] / manifest.canvas[1] }

    /// Muscles in the exercise data that the heatmap does not have, and the layers that stand in for them.
    private static let standIns = [
        "infraspinatus_teres_minor": Manifest.Muscle(layers: ["infraspinatus"], view: .back),
        // Hidden under the shoulder blade, so the rest of the rotator cuff lights up.
        "subscapularis": Manifest.Muscle(layers: ["infraspinatus", "supraspinatus"], view: .back),
        "quadratus_lumborum": Manifest.Muscle(layers: ["erector_spinae"], view: .back),
    ]

    private func muscles(_ slug: String) -> [Manifest.Muscle] {
        if let standIn = Self.standIns[slug] { return [standIn] }
        return (manifest.muscles[slug] != nil ? [slug] : manifest.aliases[slug] ?? []).compactMap { manifest.muscles[$0] }
    }

    /// The layers to light for one of the dataset's muscles. Empty when the heatmap does not know it.
    func layers(for slug: String) -> [String] { muscles(slug).flatMap(\.layers) }

    /// The side that shows the work best. Each exercise counts for the side of its first muscle, and a tie goes to the first exercise.
    func side(for exercises: [Exercise]) -> Side {
        let votes = MuscleLight.counted(exercises).compactMap { $0.primaryMuscles.first.flatMap { muscles($0).first?.view } }
        let back = votes.count { $0 == .back }
        if back * 2 == votes.count { return votes.first ?? .front }
        return back * 2 > votes.count ? .back : .front
    }

    /// The lit body seen from each of `sides`, next to each other in one image. `height` is that of the whole body in pixels,
    /// and `rows` the part of it to draw, as shares from the top.
    func render(_ muscles: [String: Double], figure: String, sides: [Side], height: Int, rows: ClosedRange<CGFloat>) -> CGImage? {
        var lit: [String: Double] = [:]
        for (slug, strength) in muscles { for layer in layers(for: slug) { lit[layer] = max(lit[layer] ?? 0, strength) } }
        let full = CGFloat(height), width = (full * aspect).rounded(), shown = (full * (rows.upperBound - rows.lowerBound)).rounded()
        guard let context = CGContext(data: nil, width: Int(width) * sides.count, height: Int(shown), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        var parts: [(url: URL, opacity: Double, frame: CGRect)] = []
        for (index, side) in sides.enumerated() {
            guard let view = manifest.figures[figure]?[side.rawValue] else { return nil }
            // Core Graphics counts from the bottom.
            let frame = CGRect(x: CGFloat(index) * width, y: shown - full + (full * rows.lowerBound).rounded(), width: width, height: full)
            func add(_ file: String, _ opacity: Double) { parts.append((folder.appending(path: "\(view.path)/half/\(file)"), opacity, frame)) }
            add(view.base, 1)
            let layers = view.layers.filter { lit[$0.key] != nil }
            for (name, layer) in layers.filter({ $0.value.deep != true }) + layers.filter({ $0.value.deep == true }) {
                add(layer.L.file, lit[name]!)
                add(layer.R.file, lit[name]!)
            }
        }
        // Reading the pictures is nearly all of the work, so they are read side by side.
        let images = Mutex([CGImage?](repeating: nil, count: parts.count)), urls = parts.map(\.url)
        DispatchQueue.concurrentPerform(iterations: urls.count) { i in
            let image = image(urls[i], height: height)
            images.withLock { $0[i] = image }
        }
        for (part, image) in zip(parts, images.withLock { $0 }) {
            guard let image else { continue }
            context.setAlpha(part.opacity)
            context.draw(image, in: part.frame)
        }
        return context.makeImage()
    }

    /// Decoded straight to the size needed, so a large picture never stays in memory.
    private func image(_ url: URL, height: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: height,
        ] as CFDictionary)
    }
}
