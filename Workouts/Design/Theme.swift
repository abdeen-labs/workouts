// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

enum Metric {
    static let margin: CGFloat = 24
    static let buttonHeight: CGFloat = 56
    static let buttonRadius: CGFloat = 16
    static let sheetRadius: CGFloat = 28
    static let touch: CGFloat = 44
}

/// A size from the artboards that still follows the reader's text size.
private struct Typeface: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let em: CGFloat
    let digits: Bool

    init(size: CGFloat, weight: Font.Weight, em: CGFloat, digits: Bool) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: size >= 26 ? .largeTitle : size >= 20 ? .title3 : size >= 15 ? .body : .footnote)
        self.weight = weight
        self.em = em
        self.digits = digits
    }

    func body(content: Content) -> some View {
        content
            .font(digits ? .system(size: size, weight: weight).monospacedDigit() : .system(size: size, weight: weight))
            .tracking(size * em)
    }
}

extension View {
    func type(_ size: CGFloat, _ weight: Font.Weight = .regular, em: CGFloat = 0, digits: Bool = false) -> some View {
        modifier(Typeface(size: size, weight: weight, em: em, digits: digits))
    }

    func hairline(_ edge: VerticalEdge = .bottom) -> some View {
        overlay(alignment: edge == .bottom ? .bottom : .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    /// The look every sheet shares: flat dark background, large corners, our own grabber.
    func sheetStyle(_ detents: Set<PresentationDetent> = [.large]) -> some View {
        safeAreaInset(edge: .top, spacing: 0) { SheetGrabber() }.sheetChrome(detents)
    }

    /// For sheets that place the grabber themselves.
    func sheetChrome(_ detents: Set<PresentationDetent> = [.large]) -> some View {
        background(Palette.sheet)
        .presentationDetents(detents)
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(Metric.sheetRadius)
        .presentationBackground(Palette.sheet)
        .foregroundStyle(Palette.primary)
        .preferredColorScheme(.dark)
    }
}

struct SheetGrabber: View {
    var body: some View {
        Capsule().fill(Palette.grabber).frame(width: 36, height: 5).padding(.top, 10).padding(.bottom, 4)
            .frame(maxWidth: .infinity)
            .background(Palette.sheet)
            .accessibilityHidden(true)
    }
}

/// "WORKOUTS", "RECENT": the small heading over a list.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).textCase(.uppercase)
            .type(12, .semibold, em: 0.08, digits: true)
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The wide button at the bottom of a screen.
struct WideButton: ButtonStyle {
    enum Look { case filled, outline, active, destructive }
    var look: Look = .filled
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(17, .semibold)
            .foregroundStyle(look == .outline || look == .destructive ? Palette.primary : Palette.background)
            .frame(maxWidth: .infinity, minHeight: Metric.buttonHeight)
            .background {
                let shape = RoundedRectangle(cornerRadius: Metric.buttonRadius, style: .continuous)
                switch look {
                case .filled: shape.fill(Palette.primary)
                case .active: shape.fill(Palette.accent)
                case .destructive: shape.fill(Palette.destructive)
                case .outline: shape.strokeBorder(Palette.placeholder, lineWidth: 1.5)
                }
            }
            .contentShape(.rect)
            .opacity(isEnabled ? configuration.isPressed ? 0.7 : 1 : 0.35)
            .haptic(on: configuration.isPressed) { $1 ? .press : nil }
    }
}

extension ButtonStyle where Self == WideButton {
    static var wide: WideButton { WideButton() }
    static func wide(_ look: WideButton.Look) -> WideButton { WideButton(look: look) }
}

/// Text or row buttons: they only dim. One that does something right here, instead of opening a page, is also felt.
struct QuietButton: ButtonStyle {
    var haptic: Haptic?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).opacity(configuration.isPressed ? 0.6 : 1)
            .haptic(on: configuration.isPressed) { $1 ? haptic : nil }
    }
}

extension ButtonStyle where Self == QuietButton {
    static var quiet: QuietButton { QuietButton() }
    static func quiet(_ haptic: Haptic) -> QuietButton { QuietButton(haptic: haptic) }
}

/// Three dots that open what can be done with the thing they are next to.
struct MoreMenu<Items: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder var items: Items

    init(_ label: LocalizedStringKey, @ViewBuilder items: () -> Items) {
        self.label = label
        self.items = items()
    }

    var body: some View {
        Menu { items } label: {
            Icon("ellipsis", size: 18).foregroundStyle(Palette.secondary).frame(width: Metric.touch, height: Metric.touch, alignment: .trailing)
                .contentShape(.rect)
        }
        .buttonStyle(.quiet)
        .accessibilityLabel(Text(label))
    }
}

struct Icon: View {
    let name: String
    var size: CGFloat = 20
    init(_ name: String, size: CGFloat = 20) { self.name = name; self.size = size }

    var body: some View {
        Image(systemName: name).resizable().scaledToFit().fontWeight(.regular).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A row in a sheet: optional icon, title, second line, and something on the right.
struct SheetRow<Trailing: View>: View {
    var icon: String?
    let title: String
    var detail: String?
    var isQuiet = false
    var minHeight: CGFloat = 64
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            if let icon { Icon(icon, size: 18).frame(width: 22).foregroundStyle(Palette.secondary) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).type(17, .medium).foregroundStyle(isQuiet ? Palette.secondary : Palette.primary)
                if let detail { Text(detail).type(13, digits: true).foregroundStyle(Palette.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 8)
        .frame(minHeight: minHeight)
        .hairline()
        .contentShape(.rect)
    }
}

extension SheetRow where Trailing == EmptyView {
    init(icon: String? = nil, title: String, detail: String? = nil, isQuiet: Bool = false) {
        self.init(icon: icon, title: title, detail: detail, isQuiet: isQuiet) { EmptyView() }
    }
}

/// The value and chevron on the right of a settings row.
struct RowValue: View {
    var value: String?
    var body: some View {
        HStack(spacing: 4) {
            if let value { Text(value).type(15, digits: true).multilineTextAlignment(.trailing) }
            Icon("chevron.right", size: 12).frame(width: 20)
        }
        .foregroundStyle(Palette.secondary)
    }
}

struct SelectionMark: View {
    let isOn: Bool
    var body: some View {
        ZStack {
            if isOn {
                Circle().fill(Palette.primary)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.background)
            } else {
                Circle().strokeBorder(Palette.placeholder, lineWidth: 1.5)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// On is white like the buttons: orange stays for what the user has done.
struct PlainSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 16) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                Capsule().fill(configuration.isOn ? Palette.primary : Palette.upcoming)
                    .frame(width: 51, height: 31)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Palette.background : Palette.secondary).padding(3)
                    }
            }
            .frame(minHeight: Metric.touch)
            .contentShape(.rect)
        }
        .buttonStyle(.quiet)
        .animation(.snappy(duration: 0.2), value: configuration.isOn)
        .haptic(.pick, on: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}
