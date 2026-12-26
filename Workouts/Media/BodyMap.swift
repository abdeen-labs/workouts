// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI
import Synchronization

/// The body chosen in Settings with a workout's muscles lit. Cropped from head to hands unless something below the hips is lit.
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

    /// How high it is on a day's card, for this week in Progress, in the summary of a workout, and on a workout's own page.
    static let card: CGFloat = 250, week: CGFloat = 210, summary: CGFloat = 260, page: CGFloat = 190

    let exercises: [Exercise]
    /// Dataset muscle slugs and how strongly each is lit.
    let muscles: [String: Double]
    /// Less when the width is not enough for it.
    let height: CGFloat
    let style: Style
    let crop: Crop

    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var scale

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
    struct Request: Hashable, Sendable {
        let muscles: [String: Double]
        let figure: Sex
        let sides: [BodyMapKit.Side]
        let crop: Crop
        /// The height of the whole body.
        let pixels: Int
    }

    func request(_ kit: BodyMapKit, _ figure: Sex, scale: CGFloat) -> Request {
        let rows = crop.rows(figure)
        let sides: [BodyMapKit.Side] = style == .bothSides || crop == .whole ? [.front, .back] : [kit.side(for: exercises)]
        return Request(muscles: muscles, figure: figure, sides: sides, crop: crop, pixels: Int(height / (rows.upperBound - rows.lowerBound) * scale))
    }

    var body: some View {
        if let kit = app.media.bodyMap {
            let request = request(kit, app.settings.sex, scale: scale), rows = crop.rows(request.figure)
            let aspect = kit.aspect * CGFloat(request.sides.count) / (rows.upperBound - rows.lowerBound)
            Color.clear
                .overlay { BodyMapPicture(kit: kit, request: request) }
                .aspectRatio(aspect, contentMode: .fit)
                .frame(maxWidth: height * aspect)
                .frame(maxWidth: .infinity)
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

/// There from the first frame. When its muscles change, the old picture stays until the new one is drawn.
private struct BodyMapPicture: View {
    let kit: BodyMapKit
    let request: BodyMap.Request
    @State private var last: CGImage?

    var body: some View {
        let pictures = BodyMapPictures.shared
        // One that was not drawn ahead takes a few frames, which is better than a gap that fills in later.
        if let image = pictures.ready(request) ?? last ?? pictures.draw(request, kit) {
            Image(decorative: image, scale: 1).resizable()
                .task(id: request) { last = await pictures.image(request, kit) }
        }
    }
}

/// The body maps that were drawn. Those on the main screens are drawn ahead, before anyone opens them.
final class BodyMapPictures: Sendable {
    static let shared = BodyMapPictures(limit: 64 << 20)

    private struct Drawn {
        var images: [BodyMap.Request: (image: CGImage, used: Int)] = [:]
        var bytes = 0
        var uses = 0
    }

    private let limit: Int
    private let drawn = Mutex(Drawn())

    /// - Parameter limit: In bytes. Past it, the ones that were not used for longest go.
    init(limit: Int) { self.limit = limit }

    func ready(_ request: BodyMap.Request) -> CGImage? {
        drawn.withLock { drawn in
            drawn.uses += 1
            drawn.images[request]?.used = drawn.uses
            return drawn.images[request]?.image
        }
    }

    func draw(_ request: BodyMap.Request, _ kit: BodyMapKit) -> CGImage? {
        guard let image = kit.render(request.muscles, figure: request.figure.rawValue, sides: request.sides, height: request.pixels,
                                     rows: request.crop.rows(request.figure)) else { return nil }
        drawn.withLock { drawn in
            drawn.uses += 1
            if drawn.images.updateValue((image, drawn.uses), forKey: request) == nil { drawn.bytes += Self.bytes(image) }
            while drawn.bytes > limit, drawn.images.count > 1, let oldest = drawn.images.min(by: { $0.value.used < $1.value.used }) {
                drawn.images[oldest.key] = nil
                drawn.bytes -= Self.bytes(oldest.value.image)
            }
        }
        return image
    }

    @concurrent func image(_ request: BodyMap.Request, _ kit: BodyMapKit) async -> CGImage? { ready(request) ?? draw(request, kit) }

    private static func bytes(_ image: CGImage) -> Int { image.bytesPerRow * image.height }

    /// Draws what the screens are about to show, for as long as the app is there.
    @MainActor func follow(_ app: AppModel, scale: CGFloat) async {
        guard let kit = app.media.bodyMap else { return }
        var last: [BodyMap.Request] = []
        for await next in Observations.untilFinished({ [weak app] in app.map { .next(Self.requests($0, kit, scale)) } ?? .finish })
            where next != last {
            last = next
            for request in next where !Task.isCancelled { _ = await image(request, kit) }
        }
    }

    @MainActor private static func requests(_ app: AppModel, _ kit: BodyMapKit, _ scale: CGFloat) -> [BodyMap.Request] {
        let figure = app.settings.sex
        return maps(app).map { $0.request(kit, figure, scale: scale) }
    }

    /// The first ones are the most likely to be seen next.
    @MainActor private static func maps(_ app: AppModel) -> [BodyMap] {
        let library = app.library, day = app.selectedDay ?? app.today
        func exercises(_ ids: [String]) -> [Exercise] { ids.compactMap { library.catalog[$0] } }
        if let engine = app.engine { return [BodyMap(exercises: exercises(engine.exercises.map(\.exerciseID)), height: BodyMap.summary)] }
        let workouts = library.workouts.map { exercises($0.exerciseIDs) }
        let days = [day, day.adding(-1), day.adding(1)].flatMap { day in
            library.history.sessions(on: day).map { exercises($0.exercises.map(\.exerciseID)) } + library.openPlans(on: day).map { exercises($0.exerciseIDs) }
        }
        let week = MuscleSets.light(MuscleSets.weeks(1, history: library.history, catalog: library.catalog, today: app.today)[0])
        return (days + [[]]).map { BodyMap(exercises: $0, height: BodyMap.card) } + workouts.map { WorkoutFace.thumbnail($0) }
            + [BodyMap(light: week, height: BodyMap.week)] + workouts.map { BodyMap(exercises: $0, height: BodyMap.page) }
            + workouts.flatMap { [WorkoutFace.map($0, isCompact: true), WorkoutFace.map($0)] }
    }
}
