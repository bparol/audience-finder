import Testing
import Foundation
@testable import AudienceFinder

@Suite("PrettyJSON")
struct PrettyJSONTests {

    @Test func validObjectReturnsIndentedAndSortedKeys() {
        let input = #"{"b":2,"a":1}"#
        let out = PrettyJSON.format(input)
        #expect(out.contains("\n"))
        let aIdx = out.range(of: "\"a\"")?.lowerBound
        let bIdx = out.range(of: "\"b\"")?.lowerBound
        #expect(aIdx != nil && bIdx != nil && aIdx! < bIdx!)
    }

    @Test func invalidJSONReturnsOriginalUnchanged() {
        let bad = "not json"
        #expect(PrettyJSON.format(bad) == bad)
    }

    @Test func emptyStringReturnsEmpty() {
        #expect(PrettyJSON.format("") == "")
    }

    @Test func validArrayIsPrettyPrinted() {
        let input = #"[3,1,2]"#
        let out = PrettyJSON.format(input)
        #expect(out.contains("\n"))
        #expect(out.contains("3"))
    }
}
