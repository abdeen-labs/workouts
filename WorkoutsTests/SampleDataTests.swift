// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

@MainActor @Suite final class SampleDataTests {
    private let name = "tests.\(UUID().uuidString)"
    private lazy var folder = URL.temporaryDirectory.appending(path: name)
    private lazy var keys = KeyStore(service: name)
    private lazy var mine = UserDefaults(suiteName: name)!

    private func open(_ sample: SampleData) throws -> AppModel {
        try sample.model(folder: folder, suite: "\(name).sample", keys: keys, coachSetup: mine)
    }

    @Test func whatIsChangedStaysUntilItIsStartedOver() throws {
        let first = try open(.week)
        _ = first.library.saveWorkout(nil, name: "Mine", exercises: ["pull-up"])
        let again = try open(.week)
        #expect(again.library.workouts.map(\.name).sorted() == ["Lower Body", "Mine", "Upper Body"])
        folder = .temporaryDirectory.appending(path: "\(name)-2")
        let fresh = try open(.week)
        #expect(fresh.library.workouts.count == 2)
    }

    /// The Coach works there with the user's keys, and a key added there is still known afterwards.
    @Test func theKeysAreTheUsersOwn() throws {
        #expect(keys.save("real", for: .anthropic))
        mine.set(["anthropic"], forKey: "coachKeys")
        let app = try open(.year)
        #expect(app.coach.providers == [.anthropic])
        #expect(app.coach.review == nil)
        app.coach.choose(CoachModel(id: "one", name: "One"), from: .anthropic)
        #expect(mine.string(forKey: "coachProvider") == "anthropic")
        #expect(keys.key(for: .anthropic) == "real")
        keys.remove(.anthropic)
    }
}
