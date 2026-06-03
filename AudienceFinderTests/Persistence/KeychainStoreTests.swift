import Testing
import Foundation
@testable import AudienceFinder

@Suite("KeychainStore", .serialized)
struct KeychainStoreTests {
    let testService = "com.boguslawparol.audiencefinder.tests"
    let testKey = "unit-test-key"

    @Test func setThenGetReturnsValue() throws {
        let store = KeychainStore(service: testService)
        try store.delete(account: testKey) // ensure clean

        try store.set("sk-abc-123", account: testKey)
        let read = try store.get(account: testKey)
        #expect(read == "sk-abc-123")

        try store.delete(account: testKey)
    }

    @Test func getMissingKeyReturnsNil() throws {
        let store = KeychainStore(service: testService)
        try store.delete(account: testKey)
        #expect(try store.get(account: testKey) == nil)
    }

    @Test func setOverwritesExisting() throws {
        let store = KeychainStore(service: testService)
        try store.delete(account: testKey)

        try store.set("first", account: testKey)
        try store.set("second", account: testKey)
        #expect(try store.get(account: testKey) == "second")

        try store.delete(account: testKey)
    }

    @Test func storedItemIsNotSynchronizable() throws {
        let store = KeychainStore(service: testService)
        try store.delete(account: testKey)
        try store.set("local-only", account: testKey)

        let attrs = try store.copyAttributes(account: testKey)
        let synchronizable = attrs[kSecAttrSynchronizable as String] as? Bool
        #expect(synchronizable != true,
                "Keychain item must NOT be marked synchronizable — keys must stay on this Mac.")

        try store.delete(account: testKey)
    }
}
