// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The body with a workout's muscles lit. Cropped from head to hips unless something below the hips is lit.
struct BodyMap: View {
    /// Which part of the figure is shown, as shares of its height from the top.
    enum Crop {
        case upper, lower, whole
        var top: CGFloat { self == .lower ? 0.42 : 0 }
        var bottom: CGFloat { self == .upper ? 0.526 : 1 }
    }

    /// Dataset muscle slugs and how strongly each is lit.
    let muscles: [String: Double]
    let height: CGFloat
    let crop: Crop

    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?

    /// `closeUp` also leaves out the upper body when the work is all in the legs.
    init(exercises: [Exercise], height: CGFloat, closeUp: Bool = false) {
        muscles = MuscleLight.intensities(for: exercises)
        self.height = height
        crop = Self.crop(muscles, closeUp: closeUp)
    }

    static func crop(_ muscles: [String: Double], closeUp: Bool) -> Crop {
        func isLow(_ slug: String) -> Bool { MuscleGroup(slug: slug)?.isBelowHips == true }
        if !muscles.keys.contains(where: isLow) { return .upper }
        let primary = muscles.filter { $0.value == MuscleLight.primary }.keys
        return closeUp && primary.allSatisfy(isLow) ? .lower : .whole
    }

    private struct Request: Equatable { let muscles: [String: Double]; let pixels: Int }

    var body: some View {
        if let kit = app.media.bodyMap {
            let full = height / (crop.bottom - crop.top)
            let request = Request(muscles: muscles, pixels: Int(full * scale))
            ZStack {
                if let image {
                    Image(decorative: image, scale: scale).resizable().frame(width: full * kit.aspect, height: full)
                        .offset(y: -full * crop.top)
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
        if images.count > 12 { images.removeFirst() }
        return image
    }
}
