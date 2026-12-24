// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// The body chosen in Profile with a workout's muscles lit. Cropped from head to hands unless something below the hips is lit.
struct BodyMap: View {
    /// Which part of the figure is shown.
    enum Crop {
        case upper, lower, whole
        /// Shares of its height from the top. The upper part ends below the hands and above the hem of the shorts.
        func rows(_ figure: Sex) -> ClosedRange<CGFloat> {
            switch self {
            case .upper: 0...(figure == .male ? 0.6115 : 0.592)
            case .lower: 0.42...1
            case .whole: 0...1
            }
        }
    }

    enum Style {
        /// Front and back next to each other.
        case bothSides
        /// Only the side that shows the work best. A whole body is narrow, so it still shows both.
        case oneSide
        /// One side, and only the legs when the work is all there.
        case closeUp
    }

    let exercises: [Exercise]
    /// Dataset muscle slugs and how strongly each is lit.
    let muscles: [String: Double]
    /// Less when the width is not enough for it.
    let height: CGFloat
    let style: Style
    let crop: Crop

    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?

    init(exercises: [Exercise], height: CGFloat, style: Style = .bothSides) {
        self.exercises = exercises
        muscles = MuscleLight.intensities(for: exercises)
        self.height = height
        self.style = style
        crop = Self.crop(muscles, closeUp: style == .closeUp)
    }

    /// A whole body with muscles lit as strongly as given.
    init(light muscles: [String: Double], height: CGFloat) {
        exercises = []
        self.muscles = muscles
        self.height = height
        style = .bothSides
        crop = .whole
    }

    nonisolated static func crop(_ muscles: [String: Double], closeUp: Bool) -> Crop {
        func isLow(_ slug: String) -> Bool { MuscleGroup(slug: slug)?.isBelowHips == true }
        if !muscles.keys.contains(where: isLow) { return .upper }
        let primary = muscles.filter { $0.value == MuscleLight.primary }.keys
        return closeUp && primary.allSatisfy(isLow) ? .lower : .whole
    }

    /// What a picture is made from.
    struct Request: Hashable {
        let muscles: [String: Double]
        let figure: Sex
        let sides: [BodyMapKit.Side]
        let crop: Crop
        /// The height of the whole body.
        let pixels: Int
    }

    var body: some View {
        if let kit = app.media.bodyMap {
            let figure = app.settings.sex, rows = crop.rows(figure), share = rows.upperBound - rows.lowerBound
            let sides: [BodyMapKit.Side] = style == .bothSides || crop == .whole ? [.front, .back] : [kit.side(for: exercises)]
            let aspect = kit.aspect * CGFloat(sides.count) / share
            let request = Request(muscles: muscles, figure: figure, sides: sides, crop: crop, pixels: Int(height / share * scale))
            Color.clear
                .overlay { if let image { Image(decorative: image, scale: scale).resizable() } }
                .aspectRatio(aspect, contentMode: .fit)
                .frame(maxWidth: height * aspect)
                .frame(maxWidth: .infinity)
                .task(id: request) { image = await BodyMapCache.shared.image(kit, request) }
                .accessibilityElement()
                .accessibilityLabel(Text("Muscle map"))
                .accessibilityValue(spoken)
        }
    }

    private var spoken: Text {
        let primary = muscles.filter { $0.value == MuscleLight.primary }.keys.sorted()
        if primary.isEmpty { return Text("Nothing highlighted") }
        let groups = Set(primary.compactMap(MuscleGroup.init(slug:)))
        let secondary = muscles.keys.filter { slug in MuscleGroup(slug: slug).map { !groups.contains($0) } ?? false }.sorted()
        if secondary.isEmpty { return Text(MuscleGroup.list(primary)) }
        return Text("Primary: \(MuscleGroup.list(primary, capitalized: false)). Secondary: \(MuscleGroup.list(secondary, capitalized: false)).")
    }
}

/// Draws off the main thread and keeps the last few results.
actor BodyMapCache {
    static let shared = BodyMapCache()
    private var images: [(request: BodyMap.Request, image: CGImage)] = []

    func image(_ kit: BodyMapKit, _ request: BodyMap.Request) -> CGImage? {
        if let hit = images.first(where: { $0.request == request }) { return hit.image }
        guard let image = kit.render(request.muscles, figure: request.figure.rawValue, sides: request.sides, height: request.pixels,
                                     rows: request.crop.rows(request.figure)) else { return nil }
        images.append((request, image))
        if images.count > 12 { images.removeFirst() }
        return image
    }
}
