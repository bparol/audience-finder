import Testing
import Foundation
@testable import AudienceFinder

/// Tests use a dedicated KeychainStore service name so they don't interfere
/// with the production keychain items.
@Suite("SecretsStore", .serialized)
struct SecretsStoreTests {
    let testService = "com.boguslawparol.audiencefinder.secrets-tests"

    /// Returns a fresh KeychainStore + SecretsStore pair, both using the test
    /// service name. The consolidated item is deleted first so each test
    /// starts from a clean state.
    func makeStore() -> (KeychainStore, SecretsStore) {
        let keychain = KeychainStore(service: testService)
        try? keychain.delete(account: SecretsStore.consolidatedAccount)
        for account in SecretsStore.legacyAccounts {
            try? keychain.delete(account: account)
        }
        let secrets = SecretsStore(keychain: keychain)
        return (keychain, secrets)
    }

    // MARK: - Basic read / write

    @Test func setThenGetReturnsValue() throws {
        let (_, secrets) = makeStore()
        try secrets.setValue("sk-test-123", forKey: "claude-api-key")
        let read = secrets.value(forKey: "claude-api-key")
        #expect(read == "sk-test-123")
    }

    @Test func getMissingKeyReturnsNil() {
        let (_, secrets) = makeStore()
        #expect(secrets.value(forKey: "nonexistent-key") == nil)
    }

    @Test func setOverwritesExistingValue() throws {
        let (_, secrets) = makeStore()
        try secrets.setValue("first", forKey: "claude-api-key")
        try secrets.setValue("second", forKey: "claude-api-key")
        #expect(secrets.value(forKey: "claude-api-key") == "second")
    }

    @Test func removeValueClearsKey() throws {
        let (_, secrets) = makeStore()
        try secrets.setValue("token", forKey: "reddit-client-id")
        try secrets.removeValue(forKey: "reddit-client-id")
        #expect(secrets.value(forKey: "reddit-client-id") == nil)
    }

    @Test func setEmptyStringTreatedAsRemove() throws {
        let (_, secrets) = makeStore()
        try secrets.setValue("abc", forKey: "reddit-client-id")
        try secrets.setValue("", forKey: "reddit-client-id")
        #expect(secrets.value(forKey: "reddit-client-id") == nil)
    }

    // MARK: - Persistence across instances

    @Test func valuePersistsAcrossInstances() throws {
        let keychain = KeychainStore(service: testService)
        try? keychain.delete(account: SecretsStore.consolidatedAccount)

        let store1 = SecretsStore(keychain: keychain)
        try store1.setValue("my-secret", forKey: "claude-api-key")

        // A second instance reading from the same KeychainStore should
        // find the consolidated item and return the stored value.
        let store2 = SecretsStore(keychain: keychain)
        #expect(store2.value(forKey: "claude-api-key") == "my-secret")

        // Cleanup
        try? keychain.delete(account: SecretsStore.consolidatedAccount)
    }

    // MARK: - Migration from legacy per-account items

    @Test func firstReadMigratesLegacyItems() throws {
        let keychain = KeychainStore(service: testService)
        // Start with no consolidated item.
        try? keychain.delete(account: SecretsStore.consolidatedAccount)

        // Write legacy per-account items directly into the keychain.
        try keychain.set("my-claude-key", account: "claude-api-key")
        try keychain.set("my-client-id", account: "reddit-client-id")

        // First read triggers migration.
        let secrets = SecretsStore(keychain: keychain)
        #expect(secrets.value(forKey: "claude-api-key") == "my-claude-key")
        #expect(secrets.value(forKey: "reddit-client-id") == "my-client-id")

        // After migration, the consolidated item should exist in keychain.
        let consolidated = try keychain.get(account: SecretsStore.consolidatedAccount)
        #expect(consolidated != nil)

        // Legacy items should have been deleted.
        let legacyClaudeItem = try keychain.get(account: "claude-api-key")
        #expect(legacyClaudeItem == nil, "Legacy item should be deleted after migration")

        // Cleanup
        try? keychain.delete(account: SecretsStore.consolidatedAccount)
    }

    @Test func subsequentReadsUseConsolidatedItem() throws {
        let keychain = KeychainStore(service: testService)
        try? keychain.delete(account: SecretsStore.consolidatedAccount)

        // Write one legacy item.
        try keychain.set("legacy-value", account: "claude-api-key")

        // First instance triggers migration and writes consolidated item.
        let store1 = SecretsStore(keychain: keychain)
        _ = store1.value(forKey: "claude-api-key")  // ensure loaded

        // Second instance should read from consolidated item (one keychain
        // read) rather than re-reading legacy accounts.
        let store2 = SecretsStore(keychain: keychain)
        #expect(store2.value(forKey: "claude-api-key") == "legacy-value")

        // Cleanup
        try? keychain.delete(account: SecretsStore.consolidatedAccount)
    }

    @Test func migrationIgnoresEmptyLegacyItems() throws {
        let keychain = KeychainStore(service: testService)
        try? keychain.delete(account: SecretsStore.consolidatedAccount)
        // No legacy items written — migration produces an empty blob.
        let secrets = SecretsStore(keychain: keychain)
        #expect(secrets.value(forKey: "claude-api-key") == nil)

        // Cleanup
        try? keychain.delete(account: SecretsStore.consolidatedAccount)
    }
}
