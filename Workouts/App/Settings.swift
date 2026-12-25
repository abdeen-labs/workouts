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
    /// The part of the photo that is shown.
    @ObservationIgnored private let photoFile: URL
    /// All of it, to choose another part later.
    @ObservationIgnored private let wholePhotoFile: URL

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
    private(set) var photoCrop: PhotoCrop
    /// The day the app was first opened. Days before it are not judged.
    var firstUse: DayKey { didSet { defaults.set(firstUse.description, forKey: "firstUse") } }

    init(defaults: UserDefaults, today: DayKey, folder: URL) {
        self.defaults = defaults
        photoFile = folder.appending(path: "profile.jpg")
        wholePhotoFile = folder.appending(path: "profile-whole.jpg")
        photo = (try? Data(contentsOf: photoFile)).flatMap { Self.image($0, pixels: Self.shownPixels) }
        photoCrop = defaults.data(forKey: "photoCrop").flatMap { try? JSONDecoder().decode(PhotoCrop.self, from: $0) } ?? PhotoCrop()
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

    /// Shows this part of a photo, or another part of the one there is. False when it cannot be saved.
    func setPhoto(_ new: CGImage? = nil, crop: PhotoCrop) -> Bool {
        guard let whole = new ?? wholePhoto, let shown = Self.cut(whole, to: crop), let small = Self.jpeg(shown) else { return false }
        do {
            try FileManager.default.createDirectory(at: photoFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            if new != nil || !FileManager.default.fileExists(atPath: wholePhotoFile.path) {
                guard let large = Self.jpeg(whole) else { return false }
                try large.write(to: wholePhotoFile, options: .atomic)
            }
            try small.write(to: photoFile, options: .atomic)
        } catch { return false }
        photo = shown
        photoCrop = crop
        save(crop, "photoCrop")
        return true
    }

    func removePhoto() {
        for file in [photoFile, wholePhotoFile] { try? FileManager.default.removeItem(at: file) }
        defaults.removeObject(forKey: "photoCrop")
        photoCrop = PhotoCrop()
        photo = nil
    }

    /// The photo as it was picked. One from before it could be cropped is only there as it was shown.
    var wholePhoto: CGImage? {
        ((try? Data(contentsOf: wholePhotoFile)) ?? (try? Data(contentsOf: photoFile))).flatMap { Self.image($0, pixels: Self.wholePixels) }
    }

    /// A picked file as a picture that is upright and not larger than needed. Nil when it cannot be read.
    @concurrent nonisolated static func readPhoto(_ data: Data) async -> CGImage? { image(data, pixels: wholePixels) }

    private nonisolated static let shownPixels = 512
    private nonisolated static let wholePixels = 2048

    private nonisolated static func image(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ] as CFDictionary)
    }

    private static func cut(_ photo: CGImage, to crop: PhotoCrop) -> CGImage? {
        let part = crop.rect(in: CGSize(width: photo.width, height: photo.height)), side = min(shownPixels, Int(part.width.rounded()))
        guard side > 0, let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        // The context counts from the bottom, the crop from the top.
        let scale = CGFloat(side) / part.width, height = CGFloat(photo.height)
        context.draw(photo, in: CGRect(x: -part.minX * scale, y: -(height - part.maxY) * scale, width: CGFloat(photo.width) * scale, height: height * scale))
        return context.makeImage()
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let file = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(file, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(writer, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(writer) ? file as Data : nil
    }

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

enum Sex: String, CaseIterable, Sendable {
    case male, female
}
