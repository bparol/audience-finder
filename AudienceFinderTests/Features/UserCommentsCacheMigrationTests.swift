import Testing
import Foundation
@testable import AudienceFinder

@MainActor
@Suite("User comments cache migration")
struct UserCommentsCacheMigrationTests {

    @Test func legacyCacheReadsAsMigratedComments() throws {
        let legacyJSON = """
        {
          "comments": {
            "abc123": {
              "id": "abc123",
              "author": "redditUser",
              "body": "old reply",
              "score": 5,
              "createdUTC": "2026-05-01T12:00:00Z",
              "permalink": "/r/swift/comments/post1/abc123/",
              "parentID": "post1",
              "linkID": "post1"
            }
          },
          "feedFetchedAt": "2026-05-01T12:00:00Z",
          "feedUsername": "redditUser"
        }
        """
        let blob = legacyJSON.data(using: .utf8)!

        let name = "cache-migration-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }

        defaults.set(blob, forKey: "audiencefinder.reddit.user-comments-cache")

        let migrated = SearchStageViewModel.testLoadCacheMigrating(from: defaults)

        #expect(migrated != nil)
        #expect(migrated?.comments.count == 1)
        let c = migrated?.comments["abc123"]
        #expect(c?.platform == .reddit)
        #expect(c?.threadID == "post1")
        #expect(c?.parentID == "post1")
        #expect(c?.body == "old reply")

        // Legacy key should be deleted, new key should be set.
        #expect(defaults.object(forKey: "audiencefinder.reddit.user-comments-cache") == nil)
        #expect(defaults.data(forKey: "audiencefinder.user-comments-cache") != nil)
    }

    @Test func roundTripUnderNewKey() throws {
        // After migration, subsequent loads should read from the new key
        // directly and produce the same shape.
        let name = "cache-migration-roundtrip-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }

        // Seed an already-migrated cache directly under the new key.
        let envelope = """
        {
          "comments": {
            "x1": {
              "id": "x1",
              "platform": "hacker_news",
              "author": "pg",
              "body": "hi",
              "score": 1,
              "createdUTC": "2026-05-01T12:00:00Z",
              "permalink": "https://news.ycombinator.com/item?id=x1",
              "parentID": "p",
              "threadID": "t"
            }
          },
          "feedFetchedAt": "2026-05-01T12:00:00Z",
          "feedUsername": "pg"
        }
        """
        defaults.set(envelope.data(using: .utf8)!, forKey: "audiencefinder.user-comments-cache")

        let loaded = SearchStageViewModel.testLoadCacheMigrating(from: defaults)
        #expect(loaded?.comments["x1"]?.platform == .hackerNews)
        #expect(loaded?.comments["x1"]?.threadID == "t")
        #expect(loaded?.comments["x1"]?.parentID == "p")
    }
}
