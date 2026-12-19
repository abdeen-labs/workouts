// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The body with a workout's muscles lit. Cropped from head to hips unless something below the hips is lit.
struct BodyMap: View {
    /// Dataset muscle slugs and how strongly each is lit.
    let muscles: [String: Double]
    let height: CGFloat

    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?

    /// Head to hips, as a share of the whole figure.
    private static let crop: CGFloat = 0.526

    init(exercises: [Exercise], height: CGFloat) {
        muscles = MuscleLight.intensities(for: exercises)
        self.height = height
    }

    private var isCropped: Bool { !muscles.keys.contains { MuscleGroup(slug: $0)?.isBelowHips == true } }

    private struct Request: Equatable { let muscles: [String: Double]; let pixels: Int }

    var body: some View {
        if let kit = app.media.bodyMap {
            let full = isCropped ? height / Self.crop : height
            let request = Request(muscles: muscles, pixels: Int(full * scale))
            ZStack {
                if let image {
                    Image(decorative: image, scale: scale).resizable().frame(width: full * kit.aspect, height: full)
                }
            }
            .frame(height: height, alignment: .top)
            .frame(maxWidth: .infinity)
            .clipped()
            .task(id: request) {
                image = await BodyMapCache.shared.image(kit, request.muscles, height: request.pixels)
            }
            .accessibilityHidden(true)
            .contentShape(.rect)
            // Spoken from here, because the picture itself is the whole figure and reaches under what is below it.
            .overlay {
                Color.clear.accessibilityElement().accessibilityLabel(Text("Muscle map")).accessibilityValue(spoken).allowsHitTesting(false)
            }
        }
    }

    private var spoken: Text {
        let primary = muscles.filter { $0.value == MuscleLight.primary }.keys.sorted()
        return Text(primary.isEmpty ? String(localized: "Nothing highlighted") : MuscleGroup.list(primary))
    }
}

/// Draws off the main thread and keeps the last few results.
actor BodyMapCache {
    static let shared = BodyMapCache()
    private var images: [(key: String, image: CGImage)] = []

    func image(_ kit: BodyMapKit, _ muscles: [String: Double], height: Int) -> CGImage? {
        let key = "\(height)|" + muscles.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
        if let hit = images.first(where: { $0.key == key }) { return hit.image }
        guard let image = kit.render(muscles, height: height) else { return nil }
        images.append((key, image))
        if images.count > 6 { images.removeFirst() }
        return image
    }
}
