// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

struct KeypadTray: View {
    let pad: Keypad?
    /// The line above the keys. It keeps its place when it is empty, so that they never move.
    let hint: String
    let action: LocalizedStringKey
    let press: ((inout Keypad) -> Void) -> Void
    let next: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(hint.isEmpty ? " " : hint).type(14, digits: true).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow { digit(1); digit(2); digit(3); step(-1, pad) }
                GridRow { digit(4); digit(5); digit(6); step(1, pad) }
                GridRow {
                    digit(7); digit(8); digit(9)
                    key(Palette.control) { $0.delete() } label: { Icon("delete.left", size: 22) }.accessibilityLabel(Text("Delete"))
                }
                GridRow {
                    key(Palette.key) { $0.decimal() } label: { Text(verbatim: Locale.current.decimalSeparator ?? ".").type(26, .medium) }
                        .disabled(pad?.allowsDecimal != true).opacity(pad?.allowsDecimal == true ? 1 : 0.35)
                    digit(0)
                    Button(action: next) {
                        Text(action).type(17, .semibold).foregroundStyle(Palette.background)
                            .frame(maxWidth: .infinity, minHeight: 60)
                            .background(Palette.primary, in: .rect(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.quiet)
                    .gridCellColumns(2)
                }
            }
        }
        .padding(.top, 14).padding(.horizontal, 16)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous).fill(Palette.sheet)
                .ignoresSafeArea(edges: .bottom)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // Not for a number that was just opened.
        .haptic(on: pad) { $1?.isFresh == false ? .key : nil }
    }

    private func digit(_ value: Int) -> some View {
        key(Palette.key) { $0.digit(value) } label: { Text(value.formatted()).type(26, .medium) }
    }

    private func step(_ direction: Int, _ pad: Keypad?) -> some View {
        let size = pad.map { $0.field == .time ? Format.clock(Int($0.step)) : Format.plain($0.step) } ?? ""
        return key(Palette.control) { $0.stepBy(direction) } label: {
            Text(verbatim: (direction < 0 ? "−" : "+") + size).type(20, .medium, digits: true).foregroundStyle(Palette.secondary)
        }
    }

    private func key(_ color: Color, action: @escaping (inout Keypad) -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button { press(action) } label: {
            label().lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, minHeight: 60)
                .background(color, in: .rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.quiet)
    }
}
