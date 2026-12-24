// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// A workout as a card: its name, when it is due or was last done, what is in it, and the muscles it works.
struct WorkoutFace: View {
    let name: String
    let status: String?
    let exercises: [Exercise]
    /// Lower, for choosing one in a sheet.
    var isCompact = false
    /// What stands in the list, when that is not just the names of the exercises.
    var lines: [Line]?
    /// How many lines fit at most. The last one counts the rest.
    var most = 4
    var fill: Color?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var textSize

    static let radius: CGFloat = 24

    struct Line: Equatable {
        enum Look { case usual, added, removed }
        let name: String
        var look = Look.usual
    }

    var body: some View {
        // The largest text needs the whole width.
        let hasFigure = app.media.bodyMap != nil && !textSize.isAccessibilitySize
        let isLegs = BodyMap.crop(MuscleLight.intensities(for: exercises), closeUp: true) == .lower
        let height: CGFloat = isCompact ? 124 : 188, figure: CGFloat = isCompact ? 92 : 132
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Text(name).type(isCompact ? 18 : 22, .semibold, em: -0.01).lineLimit(2)
            if let status { Text(status).type(13, digits: true).foregroundStyle(Palette.secondary).padding(.top, 3) }
            Spacer(minLength: isCompact ? 12 : 18)
            Group {
                if isCompact { Text(exercises.map(\.name).joined(separator: ", ")).lineLimit(2).type(13, digits: true) } else { list.type(14, digits: true) }
            }
            .foregroundStyle(Palette.secondary)
        }
        .multilineTextAlignment(.leading)
        .padding(isCompact ? 18 : 20)
        .padding(.trailing, hasFigure ? figure : 0)
        .frame(maxWidth: .infinity, minHeight: hasFigure ? height : nil, alignment: .leading)
        .background(alignment: isLegs ? .topTrailing : .bottomTrailing) {
            if hasFigure {
                // It runs off the edge of the card, so it does not look cut: a torso at the bottom, legs at both ends.
                BodyMap(exercises: exercises, height: isLegs ? height * 1.2 : height - 14, style: .closeUp)
                    .frame(width: figure).padding(.trailing, 14).accessibilityHidden(true)
            }
        }
        .background(fill ?? (isCompact ? Palette.control : Palette.sheet))
        .clipShape(shape)
        .contentShape(shape)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 3) {
            let lines = lines ?? exercises.map { Line(name: $0.name) }
            let shown = lines.count > most ? most - 1 : lines.count
            ForEach(Array(lines.prefix(shown).enumerated()), id: \.offset) { text($1).lineLimit(1) }
            if lines.count > shown { Text("\(lines.count - shown) more") }
        }
    }

    private func text(_ line: Line) -> Text {
        switch line.look {
        case .usual: Text(line.name)
        case .added: Text(line.name).fontWeight(.semibold).foregroundStyle(Palette.primary).accessibilityLabel(Text("Added \(line.name)"))
        case .removed: Text(line.name).strikethrough().foregroundStyle(Palette.placeholder).accessibilityLabel(Text("Removed \(line.name)"))
        }
    }
}
