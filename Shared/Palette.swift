// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

enum Palette {
    static let background = Color(hex: 0x0C0C0D)
    static let sheet = Color(hex: 0x18181A)
    static let hairline = Color(hex: 0x262628)
    static let primary = Color(hex: 0xF4F3EF)
    static let secondary = Color(hex: 0xA3A29D)
    /// Last time's numbers, and anything that is not the user's yet.
    static let placeholder = Color(hex: 0x77766F)
    /// Only for what the user did or is doing.
    static let accent = Color(hex: 0xFF6A2B)
    /// Only for the button that deletes.
    static let destructive = Color(hex: 0xD63A3F)
    static let control = Color(hex: 0x232326)
    static let key = Color(hex: 0x2A2A2D)
    static let upcoming = Color(hex: 0x2E2E31)
    static let missed = Color(hex: 0x3A3A3D)
    static let grabber = Color(hex: 0x3A3A3D)
    static let mediaBox = Color(hex: 0xE9E8E4)
    static let footnote = Color(hex: 0x8E8D88)
}
