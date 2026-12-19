import Foundation
import Observation

/// The few things the user can set. The API key is not here: it lives in the Keychain.
@MainActor @Observable
final class Settings {
    @ObservationIgnored private let defaults: UserDefaults

    var units: UnitPreference { didSet { save(units, "units") } }
    var name: String { didSet { defaults.set(name, forKey: "name") } }
    var healthIsOn: Bool { didSet { defaults.set(healthIsOn, forKey: "healthIsOn") } }
    /// The day the app was first opened. Days before it are not judged.
    let firstUse: DayKey

    init(defaults: UserDefaults = .standard, today: DayKey) {
        self.defaults = defaults
        units = defaults.data(forKey: "units").flatMap { try? JSONDecoder().decode(UnitPreference.self, from: $0) } ?? .standard()
        name = defaults.string(forKey: "name") ?? ""
        healthIsOn = defaults.bool(forKey: "healthIsOn")
        if let saved = defaults.string(forKey: "firstUse").flatMap(DayKey.init) {
            firstUse = saved
        } else {
            firstUse = today
            defaults.set(today.description, forKey: "firstUse")
        }
    }

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
