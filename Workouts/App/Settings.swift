// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// The few things the user can set. The API keys are not here: they live in the Keychain.
@MainActor @Observable
final class Settings {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let photoFile: URL

    var units: UnitPreference { didSet { save(units, "units") } }
    var name: String { didSet { defaults.set(name, forKey: "name") } }
    var healthIsOn: Bool { didSet { defaults.set(healthIsOn, forKey: "healthIsOn") } }
    /// Off takes the Coach's tab away. Changed through `AppModel.setCoach`, which also stops what it is doing.
    var coachIsOn: Bool { didSet { defaults.set(coachIsOn, forKey: "coachIsOn") } }
    /// Whether the Coach's provider gets the user's body weight. Off until they say so.
    var sendsBodyWeight: Bool { didSet { defaults.set(sendsBodyWeight, forKey: "sendsBodyWeight") } }
    /// Whether the Coach's provider gets the last days' calories and macros. Off until they say so.
    var sendsNutrition: Bool { didSet { defaults.set(sendsNutrition, forKey: "sendsNutrition") } }
    /// Whether bodyweight sets count the user's weight, read from Apple Health. Off until they say so.
    var readsBodyWeight: Bool { didSet { defaults.set(readsBodyWeight, forKey: "readsBodyWeight") } }
    /// Whether a workout session runs along with a workout, to measure the heart rate. Off until they say so.
    var readsHeartRate: Bool { didSet { defaults.set(readsHeartRate, forKey: "readsHeartRate") } }
    /// Whether Progress shows what Apple Health has about the last days' meals. Nil until iOS asked for permission.
    var showsNutrition: Bool? { didSet { defaults.set(showsNutrition, forKey: "showsNutrition") } }
    /// On days with a planned workout.
    var workoutReminder: ReminderSetting { didSet { save(workoutReminder, "workoutReminder") } }
    /// On the day the streak would end.
    var streakReminder: ReminderSetting { didSet { save(streakReminder, "streakReminder") } }
    var sex: Sex { didSet { defaults.set(sex.rawValue, forKey: "sex") } }
    private(set) var photo: CGImage?
    /// The day the app was first opened. Days before it are not judged.
    var firstUse: DayKey { didSet { defaults.set(firstUse.description, forKey: "firstUse") } }

    init(defaults: UserDefaults, today: DayKey, folder: URL) {
        self.defaults = defaults
        photoFile = folder.appending(path: "profile.jpg")
        photo = (try? Data(contentsOf: photoFile)).flatMap { Self.image($0) }
        units = defaults.data(forKey: "units").flatMap { try? JSONDecoder().decode(UnitPreference.self, from: $0) } ?? .standard()
        name = defaults.string(forKey: "name") ?? ""
        healthIsOn = defaults.bool(forKey: "healthIsOn")
        coachIsOn = defaults.object(forKey: "coachIsOn") as? Bool ?? true
        sendsBodyWeight = defaults.bool(forKey: "sendsBodyWeight")
        sendsNutrition = defaults.bool(forKey: "sendsNutrition")
        readsBodyWeight = defaults.bool(forKey: "readsBodyWeight")
        readsHeartRate = defaults.bool(forKey: "readsHeartRate")
        showsNutrition = defaults.object(forKey: "showsNutrition") as? Bool
        func reminder(_ key: String, hour: Int) -> ReminderSetting {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ReminderSetting.self, from: $0) } ?? ReminderSetting(minute: hour * 60)
        }
        workoutReminder = reminder("workoutReminder", hour: 9)
        streakReminder = reminder("streakReminder", hour: 20)
        sex = defaults.string(forKey: "sex").flatMap(Sex.init) ?? .male
        if let saved = defaults.string(forKey: "firstUse").flatMap(DayKey.init) {
            firstUse = saved
        } else {
            firstUse = today
            defaults.set(today.description, forKey: "firstUse")
        }
    }

    /// Keeps a small copy in the app. False when the picture cannot be read.
    func setPhoto(_ data: Data) -> Bool {
        guard let small = Self.image(data) else { return false }
        let file = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(file, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(writer, small, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { return false }
        do {
            try FileManager.default.createDirectory(at: photoFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (file as Data).write(to: photoFile, options: .atomic)
        } catch { return false }
        photo = small
        return true
    }

    private static func image(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
        ] as CFDictionary)
    }

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

enum Sex: String, CaseIterable, Sendable {
    case male, female
}
