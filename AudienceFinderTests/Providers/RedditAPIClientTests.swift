import Testing
import Foundation
@testable import AudienceFinder

@Suite("RedditAPIClient")
struct RedditAPIClientTests {
    @Test func searchURLComposesSubredditScoped() throws {
        let url = try #require(RedditAPIClient.searchURL(query: "moderate alcohol",
                                                          subreddit: "r/loseit",
                                                          limit: 10))
        let s = url.absoluteString
        #expect(s.hasPrefix("https://www.reddit.com/r/loseit/search.json"))
        #expect(s.contains("q=moderate%20alcohol"))
        #expect(s.contains("limit=10"))
        #expect(s.contains("restrict_sr=on"))
    }

    @Test func searchURLComposesSiteWide() throws {
        let url = try #require(RedditAPIClient.searchURL(query: "cut down on sweets",
                                                          subreddit: nil,
                                                          limit: 25))
        let s = url.absoluteString
        #expect(s.hasPrefix("https://www.reddit.com/search.json"))
        #expect(s.contains("q=cut%20down%20on%20sweets"))
        #expect(s.contains("type=link"))
    }

    @Test func decodesSearchListingFixture() throws {
        let fixture = """
        {
          "kind": "Listing",
          "data": {
            "children": [
              {
                "kind": "t3",
                "data": {
                  "id": "abc123",
                  "subreddit": "loseit",
                  "title": "Trying to moderate not eliminate",
                  "author": "person",
                  "selftext": "I keep slipping after a few days",
                  "permalink": "/r/loseit/comments/abc123/trying/",
                  "score": 42,
                  "num_comments": 7,
                  "created_utc": 1700000000.0
                }
              },
              {
                "kind": "t5",
                "data": { "id": "skip", "subreddit": "x", "title": "subreddit not post",
                          "author": null, "selftext": null, "permalink": "/r/x/",
                          "score": 0, "num_comments": 0, "created_utc": 1700000000.0 }
              }
            ]
          }
        }
        """
        let data = Data(fixture.utf8)
        let posts = try RedditAPIClient.decodePostListing(data: data,
                                                           decoder: RedditAPIClient.makeDecoder())
        #expect(posts.count == 1)
        let p = try #require(posts.first)
        #expect(p.id == "abc123")
        #expect(p.sourceLabel == "loseit")
        #expect(p.score == 42)
        #expect(p.numComments == 7)
        #expect(p.url?.absoluteString == "https://www.reddit.com/r/loseit/comments/abc123/trying/")
    }

    @Test func decodesCommentListingFixture() throws {
        let fixture = """
        [
          {
            "kind": "Listing",
            "data": { "children": [
              { "kind": "t3", "data": { "id": "abc123" } }
            ] }
          },
          {
            "kind": "Listing",
            "data": { "children": [
              { "kind": "t1", "data": {
                  "id": "c1", "author": "userA",
                  "body": "I exactly want this — moderation not elimination.",
                  "score": 15, "created_utc": 1700000100.0,
                  "permalink": "/r/loseit/comments/abc123/trying/c1/"
                }
              },
              { "kind": "more", "data": { "id": "more_id" } }
            ] }
          }
        ]
        """
        let data = Data(fixture.utf8)
        let comments = try RedditAPIClient.decodeCommentListing(data: data,
                                                                 decoder: RedditAPIClient.makeDecoder())
        #expect(comments.count == 1)
        let c = try #require(comments.first)
        #expect(c.id == "c1")
        #expect(c.author == "userA")
        #expect(c.score == 15)
        #expect(c.body.contains("moderation"))
    }
}
