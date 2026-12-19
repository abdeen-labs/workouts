// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A layered body: for each view a base image and one transparent overlay per muscle and side, all the same size.
struct BodyMapKit: Sendable {
    struct Face: Sendable {
        let width: Int
        let height: Int
        let base: URL
        /// Layer name to its files, left and right together.
        let layers: [String: [URL]]
    }

    /// Front, then back when the kit has one.
    let faces: [Face]

    init?(folder: URL) {
        struct Entry: Decodable {
            struct Muscle: Decodable { let name: String; let file: String }
            let width: Int, height: Int, base: String, muscles: [Muscle]
        }
        struct Manifest: Decodable { let front: Entry?; let back: Entry? }
        guard let data = try? Data(contentsOf: folder.appending(path: "manifest.json")),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return nil }
        faces = [manifest.front, manifest.back].compactMap { $0 }.map { entry in
            Face(width: entry.width, height: entry.height, base: folder.appending(path: entry.base),
                 layers: Dictionary(grouping: entry.muscles, by: \.name).mapValues { $0.map { folder.appending(path: $0.file) } })
        }
        if faces.isEmpty { return nil }
    }

    /// Width over height of everything side by side.
    var aspect: CGFloat { faces.reduce(0) { $0 + CGFloat($1.width) / CGFloat($1.height) } }

    /// The kit's layers for one of the dataset's muscles. A layer the kit does not have is skipped later.
    static func layers(for slug: String) -> [String] {
        switch slug {
        case "anterior_deltoid", "lateral_deltoid", "posterior_deltoid": ["deltoids"]
        case "rectus_abdominis": ["abdominals"]
        case "quadriceps": ["rectus_femoris", "vastus_medialis", "vastus_lateralis"]
        case "triceps_brachii": ["triceps", "triceps_brachii"]
        case "adductors": ["adductor_longus", "gracilis", "pectineus_sartorius"]
        case "forearm_flexors", "forearms": ["palmaris_longus", "brachioradialis"]
        default: [slug]
        }
    }

    static func layers(_ muscles: [String: Double]) -> [String: Double] {
        muscles.reduce(into: [:]) { result, muscle in
            for layer in layers(for: muscle.key) { result[layer] = max(result[layer] ?? 0, muscle.value) }
        }
    }

    /// The lit body as one image, `height` pixels tall.
    func render(_ muscles: [String: Double], height: Int) -> CGImage? {
        let lit = Self.layers(muscles)
        let widths = faces.map { Int((CGFloat(height) * CGFloat($0.width) / CGFloat($0.height)).rounded()) }
        guard let context = CGContext(data: nil, width: widths.reduce(0, +), height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        var x = 0
        for (face, width) in zip(faces, widths) {
            let frame = CGRect(x: x, y: 0, width: width, height: height)
            if let base = Self.image(face.base, height: height) { context.draw(base, in: frame) }
            for (name, files) in face.layers {
                guard let opacity = lit[name] else { continue }
                context.setAlpha(opacity)
                for file in files { if let image = Self.image(file, height: height) { context.draw(image, in: frame) } }
                context.setAlpha(1)
            }
            x += width
        }
        return context.makeImage()
    }

    /// Decoded straight to the size needed: the originals are 4,064 pixels tall.
    private static func image(_ url: URL, height: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: height,
        ] as CFDictionary)
    }
}
