// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
import UIKit
@testable import Workouts

@MainActor @Suite struct SettingsTests {
    private let name = "tests.\(UUID().uuidString)"
    private var settings: Settings {
        Settings(defaults: UserDefaults(suiteName: name)!, today: day("2026-12-19"), folder: .temporaryDirectory.appending(path: name))
    }

    /// Red on the left, blue on the right.
    private func picture(_ width: Int, _ height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).jpegData(withCompressionQuality: 0.9) { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            UIColor.blue.setFill()
            context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        }
    }

    private func isRed(_ image: CGImage) throws -> Bool {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel[0] > 150 && pixel[2] < 100
    }

    @Test func thePhotoIsCroppedAndCanBeCroppedAgainAfterARelaunch() async throws {
        let first = settings
        #expect(first.photo == nil && first.wholePhoto == nil)
        #expect(await Settings.readPhoto(Data("not a picture".utf8)) == nil)
        let picked = try #require(await Settings.readPhoto(picture(3000, 2000)))
        #expect(picked.width == 2048)

        let left = PhotoCrop(x: 0.2, y: 0.5, side: 0.5)
        #expect(first.setPhoto(picked, crop: left))
        #expect(try isRed(#require(first.photo)))

        let second = settings
        let photo = try #require(second.photo)
        #expect(photo.width == 512 && photo.height == 512)
        #expect(second.photoCrop == left)
        #expect(second.wholePhoto?.width == 2048)
        #expect(second.setPhoto(crop: PhotoCrop(x: 0.8, y: 0.5, side: 0.5)))
        #expect(try !isRed(#require(settings.photo)))
        #expect(settings.wholePhoto?.width == 2048)
    }

    @Test func aRemovedPhotoLeavesNothingBehind() async throws {
        let first = settings
        let picked = try #require(await Settings.readPhoto(picture(800, 600)))
        #expect(first.setPhoto(picked, crop: PhotoCrop(x: 0.3, y: 0.5, side: 0.6)))
        first.removePhoto()
        #expect(first.photo == nil && first.wholePhoto == nil && first.photoCrop == PhotoCrop())
        #expect(settings.photo == nil && settings.wholePhoto == nil && settings.photoCrop == PhotoCrop())
        #expect(!settings.setPhoto(crop: PhotoCrop()))
    }

    @Test func aCropStaysInsideThePhoto() {
        let size = CGSize(width: 2000, height: 1000)
        #expect(PhotoCrop().rect(in: size) == CGRect(x: 500, y: 0, width: 1000, height: 1000))
        #expect(PhotoCrop(x: 0, y: 1, side: 0.5).rect(in: size) == CGRect(x: 0, y: 500, width: 500, height: 500))
        #expect(PhotoCrop(side: 0).rect(in: size).width == PhotoCrop.fewestPixels)
        #expect(PhotoCrop(side: 3).rect(in: size).width == 1000)
        // Too small to zoom into.
        #expect(PhotoCrop(side: 0.1).rect(in: CGSize(width: 200, height: 300)).width == 200)
        let square = CGRect(x: 300, y: 200, width: 400, height: 400)
        #expect(PhotoCrop(square, in: size).rect(in: size) == square)
    }

    @Test func choicesAreRemembered() {
        let first = settings
        #expect(!first.healthIsOn)
        first.units.weight = .kg
        first.name = "Sam"
        #expect(settings.sex == .male)
        first.sex = .female
        #expect(!first.workoutReminder.isOn && !first.streakReminder.isOn)
        first.streakReminder = ReminderSetting(isOn: true, minute: 1110)
        #expect(settings.units.weight == .kg)
        #expect(settings.name == "Sam")
        #expect(settings.sex == .female)
        #expect(settings.streakReminder == ReminderSetting(isOn: true, minute: 1110) && !settings.workoutReminder.isOn)
    }
}
