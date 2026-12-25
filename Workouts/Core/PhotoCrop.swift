// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import CoreGraphics

/// The square of a photo that is shown, in shares of the photo, so it fits a copy of any size.
struct PhotoCrop: Codable, Equatable, Sendable {
    /// The middle of the square, in shares of the width and the height.
    var x = 0.5
    var y = 0.5
    /// How long its sides are, as a share of the photo's shorter side.
    var side = 1.0

    /// Closer than this, the photo gets blurry where it is shown largest: 96 points, three pixels each.
    static let fewestPixels: CGFloat = 288

    static func smallestSide(in size: CGSize) -> Double {
        let short = min(size.width, size.height)
        return short > fewestPixels ? fewestPixels / short : 1
    }

    init(x: Double = 0.5, y: Double = 0.5, side: Double = 1) {
        self.x = x
        self.y = y
        self.side = side
    }

    init(_ rect: CGRect, in size: CGSize) {
        self.init(x: rect.midX / size.width, y: rect.midY / size.height, side: rect.width / min(size.width, size.height))
    }

    /// Always a square inside the photo.
    func rect(in size: CGSize) -> CGRect {
        let short = min(size.width, size.height)
        let length = short * min(1, max(Self.smallestSide(in: size), side))
        return CGRect(x: min(max(0, x * size.width - length / 2), size.width - length),
                      y: min(max(0, y * size.height - length / 2), size.height - length), width: length, height: length)
    }
}
