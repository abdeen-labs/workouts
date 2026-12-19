// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// What there is to show for an exercise.
enum ExerciseArt: Equatable, Sendable {
    /// A looping animated image.
    case animation(URL)
    /// Start and peak, or just one pose.
    case stills([URL])
}

/// One set of artwork on disk.
protocol ArtPack: Sendable {
    func animation(for exercise: Exercise) -> URL?
    func stills(for exercise: Exercise) -> [URL]
    var bodyMap: BodyMapKit? { get }
}

/// The only thing the screens know about artwork. To change what the app ships, change `bundled`.
struct ExerciseMedia: Sendable {
    let packs: [any ArtPack]

    /// Best source first. Any animation beats any still.
    static func bundled(_ bundle: Bundle = .main) -> ExerciseMedia {
        let packs: [(any ArtPack)?] = [PreviewPack(bundle), FreePack(bundle)]
        return ExerciseMedia(packs: packs.compactMap { $0 })
    }

    func art(for exercise: Exercise) -> ExerciseArt? {
        for pack in packs { if let url = pack.animation(for: exercise) { return .animation(url) } }
        for pack in packs {
            let stills = pack.stills(for: exercise)
            if !stills.isEmpty { return .stills(stills) }
        }
        return nil
    }

    /// The first kit any pack has. Nil hides the body map.
    var bodyMap: BodyMapKit? { packs.lazy.compactMap(\.bodyMap).first }
}

/// RepDB's paid-tier sample. Debug builds only; see scripts/bundle-data.sh.
struct PreviewPack: ArtPack {
    private let root: URL
    let bodyMap: BodyMapKit?

    init?(_ bundle: Bundle) {
        guard let root = bundle.url(forResource: "PreviewArt", withExtension: nil) else { return nil }
        self.root = root
        bodyMap = BodyMapKit(folder: root.appending(path: "muscle_heatmap"))
    }

    func animation(for exercise: Exercise) -> URL? { existing("animations/\(exercise.id).webp") }

    func stills(for exercise: Exercise) -> [URL] {
        let poses = ["start", "peak"].compactMap { existing("classic/\(exercise.id)-\($0).webp") }
        return poses.isEmpty ? [existing("classic/\(exercise.id)-main.webp")].compactMap { $0 } : poses
    }

    private func existing(_ path: String) -> URL? {
        let url = root.appending(path: path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

/// The flat stills of the free dataset.
struct FreePack: ArtPack {
    private let root: URL
    var bodyMap: BodyMapKit? { nil }

    init?(_ bundle: Bundle) {
        guard let root = bundle.url(forResource: "RepDB", withExtension: nil) else { return nil }
        self.root = root
    }

    func animation(for exercise: Exercise) -> URL? { nil }

    func stills(for exercise: Exercise) -> [URL] {
        let poses = [exercise.flatStart, exercise.flatPeak].compactMap { $0 }
        return (poses.isEmpty ? [exercise.flatMain].compactMap { $0 } : poses)
            // The dataset's paths start at its own root; the bundle keeps only the last folder.
            .map { root.appending(path: "flat").appending(path: ($0 as NSString).lastPathComponent) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}
