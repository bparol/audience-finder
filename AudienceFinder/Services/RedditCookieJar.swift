import Foundation
import WebKit

/// Owns the persisted Reddit session-cookie state.
/// Stores a `Cookie:` header string (e.g. `"name1=value1; name2=value2"`) in
/// Keychain so `RedditAPIClient` can inject it on every outbound request.
@MainActor
final class RedditCookieJar: ObservableObject {
    nonisolated static let cookieAccount = "reddit-session-cookies"
    nonisolated static let savedAtAccount = "reddit-session-cookies-saved-at"

    @Published private(set) var hasCookies: Bool = false
    @Published private(set) var savedAt: Date?

    private let secrets: SecretsStore

    init(secrets: SecretsStore) {
        self.secrets = secrets
        refresh()
    }

    /// Re-reads SecretsStore state; safe to call any time (e.g. after app comes
    /// back to foreground). Skipped during XCTest runs to avoid ACL prompts.
    func refresh() {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            hasCookies = false
            savedAt = nil
            return
        }
        let raw = secrets.value(forKey: Self.cookieAccount)
        hasCookies = (raw?.isEmpty == false)
        if let ts = secrets.value(forKey: Self.savedAtAccount),
           let d = Double(ts) {
            savedAt = Date(timeIntervalSince1970: d)
        } else {
            savedAt = nil
        }
    }

    /// Persists a Cookie-header-shaped string and the current timestamp.
    func save(cookieHeader: String) throws {
        try secrets.setValue(cookieHeader, forKey: Self.cookieAccount)
        let ts = String(Date().timeIntervalSince1970)
        try secrets.setValue(ts, forKey: Self.savedAtAccount)
        hasCookies = !cookieHeader.isEmpty
        savedAt = Date()
    }

    /// Clears the stored cookie string from SecretsStore and resets published state.
    func clear() {
        try? secrets.removeValue(forKey: Self.cookieAccount)
        try? secrets.removeValue(forKey: Self.savedAtAccount)
        hasCookies = false
        savedAt = nil
    }

    /// Synchronous read for non-MainActor callers (e.g. `RedditAPIClient`).
    /// Reads from SecretsStore in-memory cache; returns `nil` if no cookies are stored.
    nonisolated func currentCookieHeader() -> String? {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return nil
        }
        let value = secrets.value(forKey: Self.cookieAccount)
        return value.flatMap { $0.isEmpty ? nil : $0 }
    }
}
