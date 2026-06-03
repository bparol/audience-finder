import Testing
import Foundation
@testable import AudienceFinder

@Suite("HNAccountStore")
struct HNAccountStoreTests {

    @Test func emptyByDefault() {
        let defaults = makeIsolated()
        let store = HNAccountStore(defaults: defaults)
        #expect(store.username == nil)
    }

    @Test func writeReadRoundTrip() {
        let defaults = makeIsolated()
        let store = HNAccountStore(defaults: defaults)
        store.setUsername("pg")
        #expect(store.username == "pg")

        let reloaded = HNAccountStore(defaults: defaults)
        #expect(reloaded.username == "pg")
    }

    @Test func clearingViaNilOrEmpty() {
        let defaults = makeIsolated()
        let store = HNAccountStore(defaults: defaults)
        store.setUsername("pg")
        store.setUsername(nil)
        #expect(store.username == nil)

        store.setUsername("pg")
        store.setUsername("")
        #expect(store.username == nil)
    }

    @Test func whitespaceTrimmed() {
        let defaults = makeIsolated()
        let store = HNAccountStore(defaults: defaults)
        store.setUsername("  pg  ")
        #expect(store.username == "pg")
    }

    private func makeIsolated() -> UserDefaults {
        let name = "hn-account-store-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }
}
