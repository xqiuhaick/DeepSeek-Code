import Foundation
import Security

// MARK: - Credential storage

/// Stores small secrets (e.g. the DeepSeek API key) in Application Support with
/// user-only file permissions. A one-time migration reads any legacy keychain item
/// and removes it so Xcode debug rebuilds no longer trigger keychain prompts.
enum Keychain {

    private static let service = "com.deepseekcode.credentials"
    private static let appFolderName = "DeepSeekCode"

    private static var credentialsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent(appFolderName, isDirectory: true)
            .appendingPathComponent("credentials", isDirectory: true)
    }

    private static func fileURL(for account: String) -> URL {
        credentialsDirectory.appendingPathComponent(account)
    }

    /// Upsert a value. Passing an empty string deletes the item.
    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        guard !value.isEmpty else { return delete(account) }

        do {
            try FileManager.default.createDirectory(at: credentialsDirectory, withIntermediateDirectories: true)
            let url = fileURL(for: account)
            try value.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            deleteLegacyKeychainItem(account)
            return true
        } catch {
            return false
        }
    }

    /// Read a value, or nil if absent.
    static func read(_ account: String) -> String? {
        migrateFromLegacyKeychainIfNeeded(account)

        let url = fileURL(for: account)
        guard FileManager.default.fileExists(atPath: url.path),
              let value = try? String(contentsOf: url, encoding: .utf8),
              !value.isEmpty
        else { return nil }
        return value
    }

    /// Remove a value. Returns true when the item is gone (deleted or never existed).
    @discardableResult
    static func delete(_ account: String) -> Bool {
        let url = fileURL(for: account)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
        deleteLegacyKeychainItem(account)
        return !FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: Legacy keychain (migration only)

    private static func migrateFromLegacyKeychainIfNeeded(_ account: String) {
        let url = fileURL(for: account)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }

        if let legacy = readLegacyKeychainItem(account, allowUI: false), !legacy.isEmpty {
            _ = save(legacy, account: account)
            return
        }

        // One last keychain prompt for users whose legacy item still requires ACL approval.
        if let legacy = readLegacyKeychainItem(account, allowUI: true), !legacy.isEmpty {
            _ = save(legacy, account: account)
        }
    }

    private static func readLegacyKeychainItem(_ account: String, allowUI: Bool) -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        query[kSecUseAuthenticationUI as String] = allowUI
            ? kSecUseAuthenticationUIAllow
            : kSecUseAuthenticationUISkip

        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8)
        else { return nil }
        return value
    }

    @discardableResult
    private static func deleteLegacyKeychainItem(_ account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
