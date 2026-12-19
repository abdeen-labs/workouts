// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import SwiftData
import Testing
@testable import Workouts

/// Only the configuration: opening it here would open the log of whoever uses the app on this simulator.
@Suite struct StoreTests {
    /// Version 1.4 from the App Store left its workouts in `default.store`, with models this app cannot read.
    @Test func theLogIsNotInTheFileOfVersionOne() {
        let file = Store.configuration().url
        #expect(file.lastPathComponent == "Workouts.store")
        #expect(file.deletingLastPathComponent().standardizedFileURL == URL.applicationSupportDirectory.standardizedFileURL)
    }
}
