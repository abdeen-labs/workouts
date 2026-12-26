// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// Turning numbers into the text on screen.
enum Format {
    static let bodyweight = "BW"

    /// 60, 62.5: no trailing zeros and no grouping.
    static func plain(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    static func grouped(_ value: Double) -> String { value.rounded().formatted(.number.precision(.fractionLength(0))) }

    /// 0:45, 10:00, 1:02:03.
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// 3:12 for three hours and twelve minutes.
    static func hours(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    /// "14,850": whole pounds or kilograms.
    static func volume(_ kg: Double, _ unit: WeightUnit) -> String { Int(unit.fromKg(kg).rounded()).formatted() }

    /// "158 g", never broken over two lines.
    static func grams(_ grams: Double) -> String { String(localized: "\(grouped(grams))\u{A0}g") }

    /// "158 g protein · 240 g carbs · 71 g fat", as far as it was logged.
    static func macros(_ day: NutritionDay) -> String { macroList(day).joined(separator: " · ") }

    /// "2,472 cal a day", or the first of the macros when nobody counted calories.
    static func daily(_ average: NutritionDay) -> String {
        String(localized: "\(average.kcal.map { String(localized: "\(grouped($0)) cal") } ?? macroList(average).first ?? "") a day")
    }

    private static func macroList(_ day: NutritionDay) -> [String] {
        [day.protein.map { String(localized: "\(grams($0))\u{A0}protein") }, day.carbs.map { String(localized: "\(grams($0))\u{A0}carbs") },
         day.fat.map { String(localized: "\(grams($0))\u{A0}fat") }].compactMap { $0 }
    }

    static func exercises(_ count: Int) -> String { String(localized: "\(count) exercises") }

    static func minutes(_ seconds: TimeInterval) -> String { String(localized: "\(Int((seconds / 60).rounded())) min") }

    static func field(_ field: SetField, _ values: SetValues, kind: ExerciseKind) -> String? {
        switch field {
        case .weight:
            guard kind == .bodyweight else { return values.weight.map(plain) }
            guard let weight = values.weight, weight != 0 else { return bodyweight }
            return (weight < 0 ? "−" : "+") + plain(abs(weight))
        case .reps: return values.reps.map { String($0) }
        case .time: return values.seconds.map(clock)
        case .distance:
            return values.distance.map { value in
                values.distanceUnit?.isShort == true ? plain(value) : value.formatted(.number.precision(.fractionLength(2)).grouping(.never))
            }
        case .incline, .level: return values.number(field).map(plain)
        case .speed: return values.speed.map { $0.formatted(.number.precision(.fractionLength(1)).grouping(.never)) }
        }
    }

    static func unit(_ unit: DistanceUnit) -> String {
        switch unit {
        case .mi: String(localized: "mi")
        case .km: String(localized: "km")
        case .ft: String(localized: "ft")
        case .m: String(localized: "m")
        }
    }

    /// "0.50 mi", "100 ft".
    static func distance(_ values: SetValues) -> String? {
        guard let text = field(.distance, values, kind: .cardio), let unit = values.distanceUnit else { return nil }
        return "\(text) \(Format.unit(unit))"
    }

    /// "9 × 60", "5 × +25", "9", "0:50", "0.50 mi", "60 × 100 ft". The unit of a weight is named only when it is not
    /// the one in use, since the column or caption already says it.
    static func set(_ values: SetValues, kind: ExerciseKind, units: UnitPreference) -> String {
        func weight() -> String {
            let text = field(.weight, values, kind: kind) ?? "0"
            guard let unit = values.weightUnit, unit != units.weight, values.weight != 0 else { return text }
            return "\(text) \(unit.rawValue)"
        }
        switch kind {
        case .weighted: return "\(values.reps ?? 0) × \(weight())"
        case .bodyweight:
            guard let added = values.weight, added != 0 else { return "\(values.reps ?? 0)" }
            return "\(values.reps ?? 0) × \(weight())"
        case .repsOnly: return "\(values.reps ?? 0)"
        case .hold:
            let time = clock(values.seconds ?? 0)
            return values.weight == nil ? time : "\(weight()) × \(time)"
        case .cardio: return [clock(values.seconds ?? 0), distance(values)].compactMap { $0 }.joined(separator: ", ")
        case .carry: return "\(weight()) × \(distance(values) ?? "0")"
        }
    }

    /// "10 × 60 lb", "5 × +25 lb", "9 reps", "1:00", "1.10 mi".
    static func headline(_ headline: Headline) -> String {
        let values = headline.values
        switch headline.measure {
        case .bestSet: return "\(values.reps ?? 0) × \(plain(values.weight ?? 0)) \((values.weightUnit ?? .kg).rawValue)"
        case .load where (values.weight ?? 0) != 0:
            return "\(values.reps ?? 0) × \(field(.weight, values, kind: .bodyweight) ?? "") \((values.weightUnit ?? .kg).rawValue)"
        case .reps, .load: return String(localized: "\(values.reps ?? 0) reps")
        case .time: return clock(values.seconds ?? 0)
        case .distance:
            return "\(field(.distance, values, kind: .cardio) ?? "0") \(unit(values.distanceUnit ?? .km))"
        }
    }

    // MARK: Days

    /// "Saturday 19 Dec" or "Saturday, Dec 19", as the locale writes it.
    static func longDay(_ day: DayKey, today: DayKey) -> String { day.date().formatted(date(day, today: today).weekday(.wide)) }

    /// The weekday helps for the last few months. Further back the year matters more.
    static func shortDay(_ day: DayKey, today: DayKey) -> String {
        let style = date(day, today: today)
        return day.date().formatted(needsYear(day, today: today) ? style : style.weekday(.abbreviated))
    }

    static func dayAndMonth(_ day: DayKey, today: DayKey) -> String { day.date().formatted(date(day, today: today)) }

    static func month(_ day: DayKey, today: DayKey) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated)
        return day.date().formatted(needsYear(day, today: today) ? style.year() : style)
    }

    /// "Saturday" for the coming days, then "Jan 9", because there is more than one Saturday.
    static func weekday(_ day: DayKey, today: DayKey) -> String {
        (0..<7).contains(today.days(until: day)) ? day.date().formatted(.dateTime.weekday(.wide)) : dayAndMonth(day, today: today)
    }

    /// "Dec 19", or "Dec 19, 2025" when that could be taken for this year's.
    private static func date(_ day: DayKey, today: DayKey) -> Date.FormatStyle {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return needsYear(day, today: today) ? style.year() : style
    }

    private static func needsYear(_ day: DayKey, today: DayKey) -> Bool { abs(today.days(until: day)) > 300 }

    /// The small line above the date: Today, Tomorrow, Yesterday, or nothing nearer than that.
    static func relativeDay(_ day: DayKey, today: DayKey) -> String {
        switch today.days(until: day) {
        case 0: String(localized: "Today")
        case 1: String(localized: "Tomorrow")
        case -1: String(localized: "Yesterday")
        case let days where days > 1: String(localized: "In \(days) days")
        case let days: String(localized: "\(-days) days ago")
        }
    }

    /// Today, Yesterday, "Thu" within the last week, then "6 Dec".
    static func moment(_ date: Date, today: DayKey) -> String {
        let day = DayKey(date)
        return switch day.days(until: today) {
        case ...1: relativeDay(day, today: today)
        case 2...6: day.date().formatted(.dateTime.weekday(.abbreviated))
        default: dayAndMonth(day, today: today)
        }
    }

    /// "Friday" within the last week, then "6 Dec".
    static func lastDone(_ day: DayKey, today: DayKey) -> String {
        switch day.days(until: today) {
        case 0: String(localized: "Done today")
        case 1: String(localized: "Last done yesterday")
        case 2...6: String(localized: "Last done \(day.date().formatted(.dateTime.weekday(.wide)))")
        default: String(localized: "Last done \(dayAndMonth(day, today: today))")
        }
    }
}
