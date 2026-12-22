import Foundation
import Security

/// Stores user credentials (Google Calendar secret iCal URLs, BYO AI keys, GitHub update token).
/// Persists to a user-only (0600) file in ~/Library/Application Support/Yomani/ so ad-hoc signed
/// updates never lose access or trigger repeated macOS Keychain prompts, while transparently
/// migrating any legacy items previously stored in the macOS Keychain.
public enum KeychainStore {
    private static let service = "com.yomani.byo-ai-keys"
    private static let calendarFeedService = "com.yomani.google-calendar-feeds"
    private static let githubUpdateService = "com.yomani.github-update-token"
    private static let githubUpdateAccount = "releases-pat"

    private static let lock = NSLock()

    // MARK: - Private User-Only (0600) Credential Store

    private static var credentialsFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Yomani", isDirectory: true)
            .appendingPathComponent("credentials.json")
    }

    private static func loadStoreDictionary() -> [String: String] {
        let url = credentialsFileURL
        guard let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    private static func saveStoreDictionary(_ dict: [String: String]) throws {
        let url = credentialsFileURL
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(dict)
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private static func readValue(key: String, legacyService: String, legacyAccount: String) -> String? {
        lock.lock()
        let stored = loadStoreDictionary()[key]
        lock.unlock()
        if let stored, !stored.isEmpty {
            return stored
        }
        // Seamless one-time migration from legacy macOS Keychain item if present
        if let legacy = loadLegacyKeychain(service: legacyService, account: legacyAccount) {
            lock.lock()
            var dict = loadStoreDictionary()
            dict[key] = legacy
            try? saveStoreDictionary(dict)
            lock.unlock()
            return legacy
        }
        return nil
    }

    private static func writeValue(_ value: String, key: String, legacyService: String, legacyAccount: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        defer { lock.unlock() }
        var dict = loadStoreDictionary()
        if trimmed.isEmpty {
            dict.removeValue(forKey: key)
            try saveStoreDictionary(dict)
            deleteLegacyKeychain(service: legacyService, account: legacyAccount)
            return
        }
        dict[key] = trimmed
        try saveStoreDictionary(dict)
    }

    private static func removeValue(key: String, legacyService: String, legacyAccount: String) {
        lock.lock()
        var dict = loadStoreDictionary()
        dict.removeValue(forKey: key)
        try? saveStoreDictionary(dict)
        lock.unlock()
        deleteLegacyKeychain(service: legacyService, account: legacyAccount)
    }

    // MARK: - Legacy Keychain Helpers (Read / Delete Only)

    private static func loadLegacyKeychain(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func deleteLegacyKeychain(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - BYO AI API Keys

    public static func saveAPIKey(_ key: String, for provider: AIProviderKind) throws {
        try writeValue(
            key,
            key: "ai.\(provider.rawValue)",
            legacyService: service,
            legacyAccount: provider.rawValue
        )
    }

    public static func loadAPIKey(for provider: AIProviderKind) -> String? {
        readValue(
            key: "ai.\(provider.rawValue)",
            legacyService: service,
            legacyAccount: provider.rawValue
        )
    }

    public static func deleteAPIKey(for provider: AIProviderKind) {
        removeValue(
            key: "ai.\(provider.rawValue)",
            legacyService: service,
            legacyAccount: provider.rawValue
        )
    }

    public static func hasAPIKey(for provider: AIProviderKind) -> Bool {
        loadAPIKey(for: provider) != nil
    }

    // MARK: - Private Google Calendar Secret iCal URLs

    public static func saveCalendarFeedURL(_ urlString: String, forFeedID feedID: String) throws {
        try writeValue(
            urlString,
            key: "gcal.\(feedID)",
            legacyService: calendarFeedService,
            legacyAccount: feedID
        )
    }

    public static func loadCalendarFeedURL(forFeedID feedID: String) -> String? {
        readValue(
            key: "gcal.\(feedID)",
            legacyService: calendarFeedService,
            legacyAccount: feedID
        )
    }

    public static func deleteCalendarFeedURL(forFeedID feedID: String) {
        removeValue(
            key: "gcal.\(feedID)",
            legacyService: calendarFeedService,
            legacyAccount: feedID
        )
    }

    // MARK: - Private GitHub Releases Update Token

    public static func saveGitHubUpdateToken(_ token: String) throws {
        try writeValue(
            token,
            key: "github.releases_pat",
            legacyService: githubUpdateService,
            legacyAccount: githubUpdateAccount
        )
    }

    public static func loadGitHubUpdateToken() -> String? {
        readValue(
            key: "github.releases_pat",
            legacyService: githubUpdateService,
            legacyAccount: githubUpdateAccount
        )
    }

    public static func deleteGitHubUpdateToken() {
        removeValue(
            key: "github.releases_pat",
            legacyService: githubUpdateService,
            legacyAccount: githubUpdateAccount
        )
    }

    public static func hasGitHubUpdateToken() -> Bool {
        loadGitHubUpdateToken() != nil
    }
}
