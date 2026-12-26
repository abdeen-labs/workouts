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

    static let radius: CGFloat = 24, rowRadius: CGFloat = 20
    /// How high the figure is in a row.
    static let thumbnail: CGFloat = 64

    static func thumbnail(_ exercises: [Exercise]) -> BodyMap { BodyMap(exercises: exercises, height: thumbnail, style: .closeUp) }

    struct Line: Equatable {
        enum Look { case usual, added, removed }
        let name: String
        var look = Look.usual
        /// Part of a superset together with the line above it.
        var isJoined = false

        static func all(_ list: ExerciseList, _ name: (String) -> String) -> [Line] {
            list.groups.flatMap { group in group.enumerated().map { Line(name: name($1), isJoined: $0 > 0) } }
        }
    }

    private static func height(_ isCompact: Bool) -> CGFloat { isCompact ? 124 : 188 }
    private static func isLegs(_ exercises: [Exercise]) -> Bool { BodyMap.crop(MuscleLight.intensities(for: exercises), closeUp: true) == .lower }

    static func map(_ exercises: [Exercise], isCompact: Bool = false) -> BodyMap {
        let height = height(isCompact)
        return BodyMap(exercises: exercises, height: isLegs(exercises) ? height * 1.2 : height - 14, style: .closeUp)
    }

    var body: some View {
        // The largest text needs the whole width.
        let hasFigure = app.media.bodyMap != nil && !textSize.isAccessibilitySize
        let isLegs = Self.isLegs(exercises)
        let height = Self.height(isCompact), figure: CGFloat = isCompact ? 92 : 132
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
                Self.map(exercises, isCompact: isCompact)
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
            ForEach(Array(lines.prefix(shown).enumerated()), id: \.offset) { i, line in
                let isJoined = line.isJoined, goesOn = i + 1 < shown && lines[i + 1].isJoined
                text(line).lineLimit(1)
                    .padding(.leading, isJoined || goesOn ? SupersetBar.indent : 0)
                    .background { if isJoined || goesOn { SupersetBar(isFirst: !isJoined, isLast: !goesOn, spacing: 3) } }
            }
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

/// The line at the side of exercises that are done in turns. Each of them draws its part, so it takes any height.
struct SupersetBar: View {
    static let indent: CGFloat = 12
    let isFirst: Bool
    let isLast: Bool
    /// The gap to the next one, which it bridges.
    var spacing: CGFloat = 0

    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: isFirst ? 1 : 0, bottomLeadingRadius: isLast ? 1 : 0,
                               bottomTrailingRadius: isLast ? 1 : 0, topTrailingRadius: isFirst ? 1 : 0)
            .fill(Palette.placeholder)
            .frame(width: 2)
            .padding(.top, isFirst ? 3 : 0)
            .padding(.bottom, isLast ? 3 : -spacing)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .accessibilityHidden(true)
    }
}
