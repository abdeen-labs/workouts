// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import ImageIO
import SwiftUI

/// A statue in its material. Dim until it is earned.
struct TrophyArt: View {
    let statue: Statue
    let material: TrophyMaterial
    var isEarned = true
    /// Without the empty room above a flat statue, where there is no taller one next to it.
    var isTrimmed = false
    /// Less where there is no room for it.
    var size: CGFloat

    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?

    private var request: TrophyPictures.Request { .init(statue: statue, material: material, pixels: Int(size * scale)) }

    var body: some View {
        Color.clear
            .overlay(alignment: .bottom) { if let image = image ?? TrophyPictures.shared.ready(request) { Image(decorative: image, scale: scale).resizable().scaledToFill() } }
            .saturation(isEarned ? 1 : 0.7)
            .opacity(isEarned ? 1 : 0.45)
            .aspectRatio(isTrimmed ? 1 / statue.height : 1, contentMode: .fit)
            .frame(maxWidth: size)
            .task(id: request) { image = await TrophyPictures.shared.load(request) }
            .accessibilityHidden(true)
    }
}

/// Reads the pictures off the main thread, no larger than they are shown, and keeps the ones used last.
final class TrophyPictures: Sendable {
    static let shared = TrophyPictures()

    struct Request: Hashable, Sendable {
        let statue: Statue
        let material: TrophyMaterial
        let pixels: Int
        var name: String { "trophy-\(statue.rawValue)-\(material)" }
        fileprivate var key: NSString { "\(name)-\(pixels)" as NSString }
    }

    private nonisolated(unsafe) let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 48 << 20
        return cache
    }()

    func ready(_ request: Request) -> CGImage? { cache.object(forKey: request.key) }

    func load(_ request: Request) async -> CGImage? {
        if let image = ready(request) { return image }
        return await Task.detached(priority: .userInitiated) {
            guard let image = Self.read(request) else { return nil }
            self.cache.setObject(image, forKey: request.key, cost: image.bytesPerRow * image.height)
            return image
        }.value
    }

    static func url(_ request: Request) -> URL? { Bundle.main.url(forResource: request.name, withExtension: "webp") }

    private static func read(_ request: Request) -> CGImage? {
        guard let url = url(request), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: request.pixels,
        ] as CFDictionary)
    }
}
