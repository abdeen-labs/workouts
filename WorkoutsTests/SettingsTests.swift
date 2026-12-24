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

    @Test func thePhotoIsKeptSmallAndSurvivesARelaunch() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000), format: format).jpegData(withCompressionQuality: 0.9) { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        }
        #expect(settings.photo == nil)
        #expect(settings.setPhoto(picture))
        let photo = try #require(settings.photo)
        #expect(max(photo.width, photo.height) == 512)
        #expect(!settings.setPhoto(Data("not a picture".utf8)))
        #expect(settings.photo != nil)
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
