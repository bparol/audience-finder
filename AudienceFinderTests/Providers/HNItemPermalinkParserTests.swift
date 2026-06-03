import Testing
import Foundation
@testable import AudienceFinder

@Suite("HNItemPermalinkParser")
struct HNItemPermalinkParserTests {

    @Test func urlBuildsCanonicalForm() {
        #expect(HNItemPermalinkParser.url(id: "12345678") ==
                "https://news.ycombinator.com/item?id=12345678")
    }

    @Test func parseExtractsIDFromCanonicalURL() {
        let id = HNItemPermalinkParser.parseItemID("https://news.ycombinator.com/item?id=42")
        #expect(id == "42")
    }

    @Test func parseHandlesExtraQueryParams() {
        let id = HNItemPermalinkParser.parseItemID("https://news.ycombinator.com/item?id=42&foo=bar")
        #expect(id == "42")
    }

    @Test func parseReturnsNilOnMalformedInput() {
        #expect(HNItemPermalinkParser.parseItemID("not a url") == nil)
        #expect(HNItemPermalinkParser.parseItemID("https://news.ycombinator.com/") == nil)
        #expect(HNItemPermalinkParser.parseItemID("https://news.ycombinator.com/item?id=") == nil)
        #expect(HNItemPermalinkParser.parseItemID("https://example.com/item?id=42") == nil)
    }
}
