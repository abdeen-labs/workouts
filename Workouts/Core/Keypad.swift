// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// The custom keypad's logic, without its view. It opens with a value loaded; the first digit replaces it.
struct Keypad: Equatable, Sendable {
    let field: SetField
    /// Below zero means assistance, so only bodyweight exercises allow it.
    let allowsNegative: Bool
    let step: Double
    private(set) var text: String
    /// The loaded value is still showing, untouched.
    private(set) var isFresh = true
    /// Keeps the minus when digits replace a negative number: −5 then 4, 0 gives −40.
    private(set) var isNegative: Bool
    private var replaceOnNextDigit = false

    init(field: SetField, loaded: Double?, weightUnit: WeightUnit = .lb, allowsNegative: Bool = false) {
        self.field = field
        self.allowsNegative = allowsNegative
        step = switch field {
        case .weight: weightUnit.step
        case .reps, .level: 1
        case .time: 15
        case .distance, .speed: 0.1
        case .incline: 0.5
        }
        isNegative = (loaded ?? 0) < 0
        text = loaded.map { Self.text(for: abs($0), field: field) } ?? ""
    }

    var allowsDecimal: Bool { ![.reps, .time, .level].contains(field) }

    /// What Next would enter. Nil when nothing is shown.
    var value: Double? {
        guard !text.isEmpty, text != "." else { return nil }
        if field == .time { return Double(Self.seconds(digits: text)) }
        guard let number = Double(text) else { return nil }
        return isNegative ? -number : number
    }

    var wasTyped: Bool { !isFresh }

    /// The first digit replaces a loaded or stepped number and keeps its sign.
    mutating func digit(_ digit: Int) {
        if isFresh || replaceOnNextDigit { text = "" }
        isFresh = false
        replaceOnNextDigit = false
        if text == "0" { text = "" }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 2 {
            guard parts[1].count < 2 else { return }
        } else {
            let limit = switch field { case .time: 6; case .reps: 3; default: 4 }
            guard text.count < limit else { return }
        }
        text += String(digit)
        if field == .time, text == "0" { text = "" }
    }

    mutating func decimal() {
        guard allowsDecimal else { return }
        if isFresh || replaceOnNextDigit { text = "" }
        isFresh = false
        replaceOnNextDigit = false
        guard !text.contains(".") else { return }
        text += text.isEmpty ? "0." : "."
    }

    mutating func delete() {
        if isFresh {
            // One press clears a loaded value; it was never the user's typing.
            text = ""
            isFresh = false
        } else if !text.isEmpty {
            text.removeLast()
        }
        replaceOnNextDigit = false
        if text.isEmpty { isNegative = false }
    }

    mutating func stepBy(_ direction: Int) {
        isFresh = false
        var number = (value ?? 0) + Double(direction) * step
        number = (number * 100).rounded() / 100
        if !allowsNegative { number = max(0, number) }
        isNegative = number < 0
        text = Self.text(for: abs(number), field: field)
        // After a step the next digit starts a new number, but the stepped value is the user's own.
        replaceOnNextDigit = true
    }

    /// How the field reads while the keypad is open.
    var display: String {
        if field == .time { return text.isEmpty ? "" : Format.clock(Self.seconds(digits: text)) }
        guard field == .weight, allowsNegative else { return text }
        guard let value, value != 0 || !isFresh else { return text.isEmpty ? "" : Format.bodyweight }
        if value == 0 { return Format.bodyweight }
        return (value < 0 ? "−" : "+") + text
    }

    private static func text(for value: Double, field: SetField) -> String {
        if field == .time {
            let total = Int(value)
            let digits = String(format: "%d%02d%02d", total / 3600, total / 60 % 60, total % 60)
            return String(digits.drop { $0 == "0" })
        }
        return Format.plain(value)
    }

    /// Reads typed digits as a clock: 130 is 1:30, 10000 is 1:00:00. 90 stays ninety seconds.
    static func seconds(digits: String) -> Int {
        let number = Int(digits) ?? 0
        return number / 10000 * 3600 + number / 100 % 100 * 60 + number % 100
    }
}
