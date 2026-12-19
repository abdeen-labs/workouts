// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

/// Rows with a drag handle on the right. Dragging the handle moves the row past its neighbors; VoiceOver gets Move up
/// and Move down instead.
struct ReorderList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    var handleLeads = false
    let move: (_ from: Int, _ to: Int) -> Void
    /// Nil when the items have to stay.
    let delete: ((Item) -> Void)?
    let name: (Item) -> String
    @ViewBuilder let row: (Item) -> Row

    @State private var dragged: Item.ID?
    @State private var travel: CGFloat = 0
    /// How far the dragged row's home has shifted since the drag began.
    @State private var shifted: CGFloat = 0
    @State private var heights: [Item.ID: CGFloat] = [:]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                HStack(spacing: handleLeads ? 0 : 14) {
                    if handleLeads { handle(item, index).padding(.trailing, -10).zIndex(1) }
                    row(item)
                    if !handleLeads { handle(item, index) }
                }
                .swipeToDelete("Remove", isEnabled: delete != nil) { delete?(item) }
                .hairline()
                .background(dragged == item.id ? Palette.control : .clear)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[item.id] = $0 }
                .offset(y: dragged == item.id ? travel - shifted : 0)
                .zIndex(dragged == item.id ? 1 : 0)
            }
        }
        .sensoryFeedback(.selection, trigger: shifted)
    }

    private func handle(_ item: Item, _ index: Int) -> some View {
        Icon("equal", size: 14)
            .foregroundStyle(Palette.placeholder)
            .frame(width: Metric.touch, height: Metric.touch, alignment: handleLeads ? .leading : .trailing)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag($0.translation.height, item) }
                .onEnded { _ in
                    withAnimation(.snappy(duration: 0.2)) { travel = shifted } completion: {
                        dragged = nil
                        travel = 0
                        shifted = 0
                    }
                })
            .accessibilityElement()
            .accessibilityLabel(Text("Reorder \(name(item))"))
            .accessibilityAction(named: Text("Move up")) { if index > 0 { move(index, index - 1) } }
            .accessibilityAction(named: Text("Move down")) { if index + 1 < items.count { move(index, index + 1) } }
    }

    private func drag(_ height: CGFloat, _ item: Item) {
        dragged = item.id
        travel = height
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let offset = travel - shifted
        if offset > 0, index + 1 < items.count, let next = heights[items[index + 1].id], offset > next / 2 {
            withAnimation(.snappy(duration: 0.2)) { move(index, index + 1) }
            shifted += next
        } else if offset < 0, index > 0, let previous = heights[items[index - 1].id], -offset > previous / 2 {
            withAnimation(.snappy(duration: 0.2)) { move(index, index - 1) }
            shifted -= previous
        }
    }
}
