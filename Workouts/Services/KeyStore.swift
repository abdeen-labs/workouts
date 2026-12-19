// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Security

/// The API keys, one for each provider, in the Keychain and nowhere else. They stay on this phone: not synced, and not
/// in backups that are restored to another one.
struct KeyStore: Sendable {
    /// The user's keys. Unit tests and demos run inside the same app, so they must name a service of their own.
    static let app = KeyStore(service: "com.abdeen.workouts.coach")

    let service: String

    private func query(_ provider: CoachProvider) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: provider.rawValue]
    }

    func key(for provider: CoachProvider) -> String? {
        var found: CFTypeRef?
        let ask = query(provider).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(ask as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// There is certainly no key. False while the Keychain is locked.
    func lacks(_ provider: CoachProvider) -> Bool {
        SecItemCopyMatching(query(provider) as CFDictionary, nil) == errSecItemNotFound
    }

    /// Replaces the provider's key if there is one. False when the Keychain refuses.
    func save(_ key: String, for provider: CoachProvider) -> Bool {
        let value: [CFString: Any] = [
            kSecValueData: Data(key.utf8),
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(query(provider) as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query(provider).merging(value) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    func remove(_ provider: CoachProvider) { SecItemDelete(query(provider) as CFDictionary) }
}
