import Foundation

/// All app secrets live as one JSON blob under a single Keychain item, so
/// macOS shows at most one ACL prompt per app build (instead of one per
/// individual key). Reads are cached in memory; writes go straight to the
/// underlying KeychainStore and update the cache.
///
/// Field keys in the blob match the legacy KeychainStore account names
/// for trivial migration: when the consolidated item is absent on first launch
/// under this code, we read each old per-account item individually (one final
/// round of prompts), stuff the values into the blob, write the consolidated
/// item, and delete the old items.
final class SecretsStore: @unchecked Sendable {
    static let consolidatedAccount = "app-secrets"

    /// Legacy account names migrated into the blob on first launch under this
    /// code. Field keys in the JSON blob are identical to these strings.
    static let legacyAccounts: [String] = [
        // Claude
        "claude-api-key",
        // RedditAuthService
        "reddit-client-id",
        "reddit-manual-username",
        "reddit-credentials",
        // RedditCookieJar
        "reddit-session-cookies",
        "reddit-session-cookies-saved-at",
        // Perplexity — defensive: cleans up any residual item from earlier builds
        "perplexity-api-key"
    ]

    private let keychain: KeychainStore
    private let lock = NSLock()
    private var blob: [String: String]?
    private var loaded = false

    init(keychain: KeychainStore) {
        self.keychain = keychain
    }

    /// Returns the value stored under `key`, or nil. Loads and migrates the
    /// blob from legacy per-account items on first call.
    func value(forKey key: String) -> String? {
        ensureLoaded()
        return lock.withLock { blob?[key] }
    }

    /// Sets or clears (`nil` or empty string) a key. Persists the entire blob.
    func setValue(_ value: String?, forKey key: String) throws {
        ensureLoaded()
        try lock.withLock {
            if blob == nil { blob = [:] }
            if let value, !value.isEmpty {
                blob?[key] = value
            } else {
                blob?.removeValue(forKey: key)
            }
            try persistLocked()
        }
    }

    /// Removes a key. Equivalent to `setValue(nil, forKey:)`.
    func removeValue(forKey key: String) throws {
        try setValue(nil, forKey: key)
    }

    // MARK: - Private

    private func ensureLoaded() {
        lock.withLock {
            guard !loaded else { return }
            loaded = true

            // 1. Try the consolidated item first.
            if let json = try? keychain.get(account: Self.consolidatedAccount),
               let data = json.data(using: .utf8),
               let parsed = try? JSONDecoder().decode([String: String].self, from: data) {
                blob = parsed
                return
            }

            // 2. Consolidated item missing → migrate from legacy per-account items.
            var migrated: [String: String] = [:]
            for account in Self.legacyAccounts {
                if let raw = try? keychain.get(account: account), !raw.isEmpty {
                    migrated[account] = raw
                }
            }
            blob = migrated

            // 3. Persist the consolidated blob, then delete legacy items.
            try? persistLocked()
            for account in Self.legacyAccounts {
                try? keychain.delete(account: account)
            }
        }
    }

    private func persistLocked() throws {
        guard let blob else { return }
        let data = try JSONEncoder().encode(blob)
        guard let json = String(data: data, encoding: .utf8) else {
            throw RepositoryError.persistenceFailure(detail: "SecretsStore: encode failed")
        }
        try keychain.set(json, account: Self.consolidatedAccount)
    }
}
