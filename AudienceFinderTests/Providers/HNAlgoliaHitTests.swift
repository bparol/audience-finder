import Testing
import Foundation
@testable import AudienceFinder

@Suite("HNAlgoliaHit decoding")
struct HNAlgoliaHitTests {

    @Test func decodesStoryHit() throws {
        let json = """
        {
          "objectID": "12345678",
          "title": "Ask HN: What does it take to learn Swift in 2026?",
          "url": null,
          "author": "pg",
          "points": 142,
          "num_comments": 87,
          "story_text": "I've been a JS dev for 10 years…",
          "comment_text": null,
          "story_id": null,
          "story_title": null,
          "parent_id": null,
          "created_at_i": 1717000000,
          "_tags": ["story", "ask_hn", "author_pg"]
        }
        """.data(using: .utf8)!

        let hit = try JSONDecoder().decode(HNAlgoliaHit.self, from: json)

        #expect(hit.objectID == "12345678")
        #expect(hit.title == "Ask HN: What does it take to learn Swift in 2026?")
        #expect(hit.author == "pg")
        #expect(hit.points == 142)
        #expect(hit.numComments == 87)
        #expect(hit.storyText?.hasPrefix("I've been a JS") == true)
        #expect(hit.commentText == nil)
        #expect(hit.createdAtI == 1717000000)
        #expect(hit.tags.contains("ask_hn"))
    }

    @Test func decodesCommentHit() throws {
        let json = """
        {
          "objectID": "99999",
          "title": null,
          "url": null,
          "author": "tptacek",
          "points": 23,
          "num_comments": null,
          "story_text": null,
          "comment_text": "Honestly, the type system…",
          "story_id": 12345678,
          "story_title": "Ask HN: What does it take…",
          "parent_id": 12345678,
          "created_at_i": 1717001000,
          "_tags": ["comment", "author_tptacek"]
        }
        """.data(using: .utf8)!

        let hit = try JSONDecoder().decode(HNAlgoliaHit.self, from: json)

        #expect(hit.objectID == "99999")
        #expect(hit.commentText?.hasPrefix("Honestly") == true)
        #expect(hit.storyID == 12345678)
        #expect(hit.parentID == 12345678)
        #expect(hit.tags == ["comment", "author_tptacek"])
    }
}
