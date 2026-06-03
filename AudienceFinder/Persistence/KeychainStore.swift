import Foundation
import Security

struct KeychainStore: Sendable {
    let service: String

    init(service: String = "com.boguslawparol.audiencefinder") {
        self.service = service
    }

    // MARK: - Public API

    func set(_ value: String, account: String) throws {
        let data = Data(value.utf8)
        // Always start clean: delete from both keychains to ensure a single
        // source of truth.
        try? delete(account: account)

        if useDataProtectionKeychain {
            // Prefer the Data Protection Keychain — silent access, no ACL prompts
            // even after adhoc resign. Requires the keychain-access-groups entitlement.
            var dpQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: data,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                kSecUseDataProtectionKeychain as String: true
            ]
            let dpStatus = SecItemAdd(dpQuery as CFDictionary, nil)
            if dpStatus == errSecSuccess { return }
            // If the entitlement is missing (adhoc build without keychain-access-groups),
            // fall through to file-based Keychain so data is never lost.
            if dpStatus != errSecMissingEntitlement {
                throw RepositoryError.persistenceFailure(detail: "SecItemAdd failed: \(dpStatus)")
            }
        }

        // File-based Keychain path: used when running under XCTest or when the
        // keychain-access-groups entitlement is absent (adhoc dev builds).
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            // Explicitly DO NOT sync via iCloud Keychain. Spec §4.
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw RepositoryError.persistenceFailure(detail: "SecItemAdd failed: \(status)")
        }
    }

    func get(account: String) throws -> String? {
        if useDataProtectionKeychain {
            // 1. Try the Data Protection Keychain first (silent path, requires
            //    keychain-access-groups entitlement + dev signing).
            switch copyValue(account: account, useDataProtection: true) {
            case .success(let value?): return value
            case .success(nil): break               // not found — try file-based
            case .failure(let err as NSError) where err.code == Int(errSecMissingEntitlement):
                // Entitlement missing (adhoc-signed dev build without keychain-access-groups).
                // Skip to file-based Keychain; no migration attempted.
                return try copyValue(account: account, useDataProtection: false).get()
            case .failure(let err): throw err
            }
            // 2. Fall back to the legacy file-based Keychain (one-time read;
            //    may trigger ACL prompt on first launch after migration).
            if let legacy = try? copyValue(account: account, useDataProtection: false).get() {
                // Migrate to Data Protection Keychain so the next launch is silent.
                try? set(legacy, account: account)
                return legacy
            }
            return nil
        } else {
            // Under XCTest the app lacks the keychain-access-groups entitlement
            // (adhoc-signed test runner). Use the file-based Keychain directly.
            return try copyValue(account: account, useDataProtection: false).get()
        }
    }

    func delete(account: String) throws {
        // Best-effort: remove from both keychains. Either-or-neither presence
        // is normal during migration; we don't want to surface "not found".
        _ = SecItemDelete(deleteQuery(account: account, useDataProtection: true) as CFDictionary)
        _ = SecItemDelete(deleteQuery(account: account, useDataProtection: false) as CFDictionary)
    }

    /// Internal helper used by tests to verify item attributes.
    func copyAttributes(account: String) throws -> [String: Any] {
        if useDataProtectionKeychain {
            switch rawCopyAttributes(account: account, useDataProtection: true) {
            case .success(let attrs): return attrs
            case .failure(let err as NSError) where err.code == Int(errSecMissingEntitlement):
                // Fall through to file-based when entitlement is missing.
                break
            case .failure(let err): throw err
            }
        }
        return try rawCopyAttributes(account: account, useDataProtection: false).get()
    }

    // MARK: - Private

    /// True in production; false under XCTest (adhoc-signed runner lacks the
    /// keychain-access-groups entitlement required by the Data Protection Keychain).
    private var useDataProtectionKeychain: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    }

    private func copyValue(account: String, useDataProtection: Bool) -> Result<String?, Error> {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        if useDataProtection {
            query[kSecUseDataProtectionKeychain as String] = true
        }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return .success(nil) }
        if status != errSecSuccess {
            let err = NSError(domain: NSOSStatusErrorDomain, code: Int(status))
            return .failure(err)
        }
        guard let data = item as? Data else {
            return .failure(RepositoryError.persistenceFailure(detail: "SecItemCopyMatching: unexpected result type"))
        }
        return .success(String(data: data, encoding: .utf8))
    }

    private func deleteQuery(account: String, useDataProtection: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
        if useDataProtection {
            query[kSecUseDataProtectionKeychain as String] = true
        }
        return query
    }

    private func rawCopyAttributes(account: String, useDataProtection: Bool) -> Result<[String: Any], Error> {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        if useDataProtection {
            query[kSecUseDataProtectionKeychain as String] = true
        }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status != errSecSuccess {
            let err = NSError(domain: NSOSStatusErrorDomain, code: Int(status))
            return .failure(err)
        }
        guard let dict = item as? [String: Any] else {
            return .failure(RepositoryError.persistenceFailure(detail: "copyAttributes: unexpected result type"))
        }
        return .success(dict)
    }
}
