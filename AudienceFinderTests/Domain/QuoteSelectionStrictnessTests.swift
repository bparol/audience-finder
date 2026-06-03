import Testing
import Foundation
@testable import AudienceFinder

@Suite("QuoteSelectionStrictness")
struct QuoteSelectionStrictnessTests {

    @Test func rawValuesAreLowercaseStringsForPersistence() {
        #expect(QuoteSelectionStrictness.loose.rawValue == "loose")
        #expect(QuoteSelectionStrictness.balanced.rawValue == "balanced")
        #expect(QuoteSelectionStrictness.strict.rawValue == "strict")
    }

    @Test func roundTripFromRawValueRecoversCase() {
        #expect(QuoteSelectionStrictness(rawValue: "loose") == .loose)
        #expect(QuoteSelectionStrictness(rawValue: "balanced") == .balanced)
        #expect(QuoteSelectionStrictness(rawValue: "strict") == .strict)
    }

    @Test func unknownRawValueResolvesToBalanced() {
        #expect(QuoteSelectionStrictness(persistedRawValue: nil) == .balanced)
        #expect(QuoteSelectionStrictness(persistedRawValue: "") == .balanced)
        #expect(QuoteSelectionStrictness(persistedRawValue: "weird") == .balanced)
        #expect(QuoteSelectionStrictness(persistedRawValue: "balanced") == .balanced)
    }

    @Test func defaultIsBalanced() {
        #expect(QuoteSelectionStrictness.default == .balanced)
    }

    @Test func promptFilenameMatchesResourcesNaming() {
        #expect(QuoteSelectionStrictness.loose.promptFilename == "quote-selection-loose")
        #expect(QuoteSelectionStrictness.balanced.promptFilename == "quote-selection-balanced")
        #expect(QuoteSelectionStrictness.strict.promptFilename == "quote-selection-strict")
    }

    @Test func allCasesIsLooseBalancedStrictInOrder() {
        #expect(QuoteSelectionStrictness.allCases == [.loose, .balanced, .strict])
    }

    @Test func displayNamesAreNonEmptyAndDistinct() {
        let names = QuoteSelectionStrictness.allCases.map(\.displayName)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { !$0.isEmpty })
    }
}
