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
    /// False for an item whose own rows are swiped.
    var canDelete: (Item) -> Bool = { _ in true }
    let name: (Item) -> String
    @ViewBuilder let row: (Item) -> Row

    /// The row under the finger.
    @State private var held: Item.ID?
    /// The same row until it has landed, so that it stays in front on the way down.
    @State private var front: Item.ID?
    @State private var travel: CGFloat = 0
    /// How far the held row's home has shifted since it was picked up.
    @State private var shifted: CGFloat = 0
    @State private var heights: [Item.ID: CGFloat] = [:]
    @GestureState private var isTouching = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let isHeld = held == item.id
                HStack(spacing: handleLeads ? 0 : 14) {
                    if handleLeads { handle(item, index).padding(.trailing, -10).zIndex(1) }
                    row(item)
                    if !handleLeads { handle(item, index) }
                }
                .swipeToDelete("Remove", isEnabled: delete != nil && held == nil && canDelete(item)) { delete?(item) }
                .background { card.opacity(isHeld ? 1 : 0) }
                .scaleEffect(isHeld ? 1.02 : 1)
                .animation(.snappy(duration: 0.2), value: isHeld)
                .offset(y: front == item.id ? travel - shifted : 0)
                // The line stays behind, at the bottom of the gap.
                .background(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[item.id] = $0 }
                .zIndex(front == item.id ? 1 : 0)
                // The others slide. This one is wherever the finger is.
                .transaction { if isHeld { $0.animation = nil } }
            }
        }
        .onChange(of: isTouching) { if !isTouching { drop() } }
        .haptic(on: held) { $1 == nil ? .drop : .grab }
        .haptic(on: shifted) { _, _ in held == nil ? nil : .pick }
    }

    /// What a row lies on while it is held. Wider than the row, so nothing touches its edge.
    private var card: some View {
        RoundedRectangle(cornerRadius: Metric.buttonRadius, style: .continuous).fill(Palette.key)
            .shadow(color: .black.opacity(0.6), radius: 14, y: 8)
            .padding(.horizontal, -12)
    }

    private func handle(_ item: Item, _ index: Int) -> some View {
        Icon("equal", size: 14)
            .foregroundStyle(held == item.id ? Palette.primary : Palette.placeholder)
            .frame(width: Metric.touch, height: Metric.touch, alignment: handleLeads ? .leading : .trailing)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($isTouching) { _, isTouching, _ in isTouching = true }
                .onChanged { drag($0.translation.height, item) })
            .accessibilityElement()
            .accessibilityLabel(Text("Reorder \(name(item))"))
            .accessibilityAction(named: Text("Move up")) { if index > 0 { move(index, index - 1) } }
            .accessibilityAction(named: Text("Move down")) { if index + 1 < items.count { move(index, index + 1) } }
    }

    private func drag(_ height: CGFloat, _ item: Item) {
        if held == nil {
            held = item.id
            front = item.id
            shifted = 0
        }
        guard held == item.id, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        travel = height
        // Past the middle of a neighbor, it takes that one's place.
        var target = index, offset = travel - shifted
        while target + 1 < items.count, let next = heights[items[target + 1].id], offset > next / 2 {
            target += 1
            offset -= next
        }
        while target > 0, target <= index, let previous = heights[items[target - 1].id], -offset > previous / 2 {
            target -= 1
            offset += previous
        }
        guard target != index else { return }
        shifted = travel - offset
        withAnimation(.snappy(duration: 0.25)) { move(index, target) }
    }

    private func drop() {
        withAnimation(.snappy(duration: 0.25)) {
            held = nil
            travel = shifted
        } completion: {
            if held == nil { front = nil }
        }
    }
}
