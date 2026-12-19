// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

extension View {
    /// Pulled to the left, a row opens a button that deletes it. Pulled most of the way, it is deleted at once.
    /// - Parameters:
    ///   - radius: The corners of the card it is on. Nil for a plain row.
    ///   - isAsking: For what cannot be brought back: the button grows and waits for a second tap. Set it to ask right away.
    func swipeToDelete(_ label: LocalizedStringKey, radius: CGFloat? = nil, isEnabled: Bool = true, isAsking: Binding<Bool>? = nil,
                       perform: @escaping () -> Void) -> some View {
        modifier(SwipeToDelete(label: label, radius: radius, isEnabled: isEnabled, isAsking: isAsking, onDelete: perform))
    }
}

/// The row whose button shows. There is one at a time.
@MainActor @Observable private final class OpenRow {
    static let shared = OpenRow()
    var id: UUID?
}

private struct SwipeToDelete: ViewModifier {
    let label: LocalizedStringKey
    let radius: CGFloat?
    let isEnabled: Bool
    let isAsking: Binding<Bool>?
    let onDelete: () -> Void

    @State private var id = UUID()
    @State private var offset: CGFloat = 0
    /// Where the row was when the finger came down.
    @State private var start: CGFloat?
    @State private var width: CGFloat = 0
    @AccessibilityFocusState private var buttonHasFocus: Bool

    private static let button: CGFloat = 72
    private static let question: CGFloat = 128
    private static let gap: CGFloat = 8

    private var isOpen: Bool { OpenRow.shared.id == id }
    private var asks: Bool { isAsking?.wrappedValue == true }
    /// Far enough to delete without a tap.
    private var isArmed: Bool { -offset > max(width * 0.55, Self.button * 2) }

    func body(content: Content) -> some View {
        content
            .accessibilityAction(named: Text(label)) {
                guard isEnabled else { return }
                if let isAsking { isAsking.wrappedValue = true } else { onDelete() }
            }
            .overlay {
                // While it is open, a tap on the row closes it.
                if isOpen { Color.clear.contentShape(.rect).onTapGesture { close() }.accessibilityHidden(true) }
            }
            .offset(x: offset)
            .background(alignment: .trailing) { if offset < 0 { button } }
            .gesture(HorizontalPan(accepts: { isEnabled && ($0 || isOpen) }, onChange: pan))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { old, new in
                width = new.width
                if isOpen, start == nil, old.minY != new.minY { close() }
            }
            .onChange(of: isOpen) { if !isOpen { close() } }
            .onChange(of: asks) {
                guard asks else { return close() }
                OpenRow.shared.id = id
                settle(-Self.question - Self.gap)
                buttonHasFocus = true
            }
            .onDisappear { if isOpen { OpenRow.shared.id = nil } }
            .sensoryFeedback(.impact(weight: .medium), trigger: isArmed) { _, isArmed in isArmed }
    }

    private var button: some View {
        let shape = RoundedRectangle(cornerRadius: radius ?? Metric.buttonRadius, style: .continuous)
        let shown = min(1, -offset / (Self.button + Self.gap))
        return Button { if let isAsking, !asks { isAsking.wrappedValue = true } else { delete() } } label: {
            VStack(spacing: 8) {
                Icon("trash", size: 20)
                    .scaleEffect(isArmed ? 1.25 : 0.6 + 0.4 * shown)
                    .animation(.snappy(duration: 0.2), value: isArmed)
                if asks { Text("Delete").type(16, .semibold).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 8) }
            }
            .foregroundStyle(Palette.primary)
            .frame(width: max(0, -offset - Self.gap))
            .frame(maxHeight: .infinity)
            .background(Palette.destructive)
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.quiet)
        .padding(.vertical, radius == nil ? 5 : 0)
        .opacity(shown)
        .accessibilityLabel(Text(label))
        .accessibilityFocused($buttonHasFocus)
    }

    private func pan(_ phase: HorizontalPan.Phase) {
        switch phase {
        case .changed(let x):
            if start == nil {
                start = offset
                OpenRow.shared.id = id
            }
            offset = min(0, (start ?? 0) + x)
        case .ended(_, let velocity):
            start = nil
            if isArmed, let isAsking {
                // Asked already: back to the question.
                if asks { settle(-Self.question - Self.gap) } else { isAsking.wrappedValue = true }
            } else if isArmed {
                delete()
            } else if asks, velocity < 300, -offset > Self.question / 2 {
                settle(-Self.question - Self.gap)
            } else if velocity < -300 || (velocity < 300 && -offset > Self.button / 2) {
                settle(-Self.button - Self.gap)
            } else {
                close()
            }
        case .cancelled:
            start = nil
            close()
        }
    }

    private func close() {
        if isOpen { OpenRow.shared.id = nil }
        if asks { isAsking?.wrappedValue = false }
        settle(0)
    }

    private func settle(_ x: CGFloat) {
        guard offset != x else { return }
        withAnimation(.snappy(duration: 0.28)) { offset = x }
    }

    private func delete() {
        withAnimation(.snappy(duration: 0.22)) { offset = -width - Self.gap - Metric.margin } completion: { onDelete() }
    }
}
