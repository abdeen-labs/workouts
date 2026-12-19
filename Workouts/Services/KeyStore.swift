// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Security

/// The API key, in the Keychain and nowhere else. It stays on this phone: not synced, and not in backups that are
/// restored to another one.
struct KeyStore: Sendable {
    var service = "com.abdeen.workouts.coach"

    private func query(_ provider: CoachProvider) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: provider.rawValue]
    }

    func key(for provider: CoachProvider) -> String? {
        var found: CFTypeRef?
        let ask = query(provider).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(ask as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves this key and forgets any other. False when the Keychain refuses.
    func save(_ key: String, for provider: CoachProvider) -> Bool {
        removeAll()
        let item = query(provider).merging([
            kSecValueData: Data(key.utf8),
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func removeAll() {
        for provider in CoachProvider.allCases { SecItemDelete(query(provider) as CFDictionary) }
    }
}
