import Testing
import Foundation
@testable import AudienceFinder

@Suite("RedditPermalinkParser")
struct RedditPermalinkParserTests {

    @Test func parsesPostURL() throws {
        let p = try #require(RedditPermalinkParser.parse("https://www.reddit.com/r/loseit/comments/abc123/some_slug/"))
        #expect(p.subreddit == "loseit")
        #expect(p.postID == "abc123")
        #expect(p.commentID == nil)
    }

    @Test func parsesCommentURL() throws {
        let p = try #require(RedditPermalinkParser.parse("https://www.reddit.com/r/loseit/comments/abc123/slug/xyz789/"))
        #expect(p.subreddit == "loseit")
        #expect(p.postID == "abc123")
        #expect(p.commentID == "xyz789")
    }

    @Test func parsesPathOnly() throws {
        let p = try #require(RedditPermalinkParser.parse("/r/stopdrinking/comments/pid/slug/"))
        #expect(p.subreddit == "stopdrinking")
        #expect(p.postID == "pid")
    }

    @Test func nilOnMalformed() {
        #expect(RedditPermalinkParser.parse("") == nil)
        #expect(RedditPermalinkParser.parse("not a url") == nil)
        #expect(RedditPermalinkParser.parse("https://example.com/foo/bar") == nil)
        #expect(RedditPermalinkParser.parse("https://www.reddit.com/r/loseit/") == nil)
    }
}
