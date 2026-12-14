import Foundation
import Security

// MARK: - Keychain helpers: Tomo's AI key (TomoAI) and the Zenbu session (TomoZenbuAccount) are saved here, never in a file

public enum Keychain {
    /// This build's bundle ID, so a Debug build (`….debug`) never reads, or asks for, the owner's items (#54). Only
    /// Debug builds save an AI key (`TomoAI.isAvailable`); the ones saved before under "co.zenbu.tomodachi" stay unread.
    public static var service: String { Bundle.main.bundleIdentifier ?? "Tomodachi" }

    /// When an item can be read. Both stay on this device: never synced to iCloud, never moved to another device.
    public enum Access: Sendable {
        /// Only while the device is unlocked (the AI key).
        case whileUnlocked
        /// After the first unlock since it started, in the data protection keychain on the Mac too (the Zenbu
        /// session, #294), so a sync in the background can still read it.
        case afterFirstUnlock
    }

    /// Saves `value` under `key`, replacing what was there; false if the keychain refused it.
    @discardableResult
    public static func save(key: String, value: String, access: Access = .whileUnlocked) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        SecItemDelete(query(key, access) as CFDictionary)   // the update pattern: delete, then add
        var item = query(key, access)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = access == .whileUnlocked
            ? kSecAttrAccessibleWhenUnlockedThisDeviceOnly : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        item[kSecAttrSynchronizable as String] = kCFBooleanFalse!
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    public static func load(key: String, access: Access = .whileUnlocked) -> String? {
        var lookup = query(key, access)
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func delete(key: String, access: Access = .whileUnlocked) {
        SecItemDelete(query(key, access) as CFDictionary)
    }

    /// The item's address. `afterFirstUnlock` items live in the data protection keychain (the iPhone's only one; on the
    /// Mac, the one that keeps the accessibility class), the AI key where it always was.
    private static func query(_ key: String, _ access: Access) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        if access == .afterFirstUnlock { q[kSecUseDataProtectionKeychain as String] = true }
        return q
    }
}
