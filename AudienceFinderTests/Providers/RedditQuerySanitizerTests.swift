import Testing
import Foundation
@testable import AudienceFinder

@Suite("RedditQuerySanitizer")
struct RedditQuerySanitizerTests {

    @Test func plainKeywordsPassThrough() {
        #expect(RedditQuerySanitizer.sanitize("seal broken junk food") == "seal broken junk food")
    }

    @Test func stripsLuceneReservedChars() {
        #expect(RedditQuerySanitizer.sanitize("title:foo (bar) [baz] +qux") == "titlefoo bar baz qux")
    }

    @Test func keepsBalancedDoubleQuotes() {
        #expect(RedditQuerySanitizer.sanitize("\"strait of hormuz\" geopolitics") == "\"strait of hormuz\" geopolitics")
    }

    @Test func dropsUnbalancedDoubleQuotes() {
        #expect(RedditQuerySanitizer.sanitize("\"strait of hormuz geopolitics") == "strait of hormuz geopolitics")
    }

    @Test func keepsMidWordApostrophes() {
        #expect(RedditQuerySanitizer.sanitize("I'm cutting back drinking") == "I'm cutting back drinking")
    }

    @Test func stripsAndOrSymbols() {
        // & and | are Lucene's && and || operator chars when doubled.
        #expect(RedditQuerySanitizer.sanitize("alpha & beta | gamma") == "alpha beta gamma")
    }

    @Test func stripsHyphensToAvoidNotOperator() {
        #expect(RedditQuerySanitizer.sanitize("tenerife -timeshare") == "tenerife timeshare")
    }

    @Test func collapsesWhitespaceRuns() {
        #expect(RedditQuerySanitizer.sanitize("alpha   beta\tgamma") == "alpha beta gamma")
    }

    @Test func trimsLeadingAndTrailingWhitespace() {
        #expect(RedditQuerySanitizer.sanitize("   alpha beta   ") == "alpha beta")
    }

    @Test func handlesEmptyString() {
        #expect(RedditQuerySanitizer.sanitize("") == "")
    }

    @Test func stripsAllReservedReturnsEmpty() {
        #expect(RedditQuerySanitizer.sanitize("+!(){}[]^~*?:\\/") == "")
    }

    @Test func keepsNonLatinLetters() {
        // Accented + CJK letters are letters; preserve them.
        #expect(RedditQuerySanitizer.sanitize("café 友達 jeden") == "café 友達 jeden")
    }
}
