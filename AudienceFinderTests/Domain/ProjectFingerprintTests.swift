import Testing
import Foundation
@testable import AudienceFinder

@Suite("ProjectFingerprint")
struct ProjectFingerprintTests {

    private func makePhrase(_ s: String) -> TopicPhrase {
        TopicPhrase(phrase: s, rationale: "", isCustom: false)
    }

    private func makeProjectRecord(
        problemApprovedAt: Date? = Date(timeIntervalSince1970: 1_700_000_000),
        solutionApprovedAt: Date? = Date(timeIntervalSince1970: 1_700_001_000),
        topicsApprovedAt: Date? = Date(timeIntervalSince1970: 1_700_002_000),
        phrases: [String] = ["moderate alcohol", "cut back drinking"]
    ) -> ProjectRecord {
        ProjectRecord(
            id: UUID(),
            name: "P",
            createdAt: Date(),
            updatedAt: Date(),
            stage: .search,
            inputDescription: nil,
            materials: [],
            problem: nil,
            problemApprovedAt: problemApprovedAt,
            solution: nil,
            solutionApprovedAt: solutionApprovedAt,
            topics: TopicsRecord(
                id: UUID(),
                draft: TopicsDraft(phrases: phrases.map { makePhrase($0) }),
                approvedAt: topicsApprovedAt
            ),
            topicsApprovedAt: topicsApprovedAt,
            latestSearch: nil,
            llmProviderId: LLMProviderID.claude.rawValue,
            llmModelId: "claude-sonnet-4-6",
            quoteSelectionStrictness: QuoteSelectionStrictness.balanced.rawValue
        )
    }

    @Test func identicalProjectsHaveEqualFingerprints() {
        let p1 = makeProjectRecord()
        let p2 = makeProjectRecord(
            problemApprovedAt: p1.problemApprovedAt,
            solutionApprovedAt: p1.solutionApprovedAt,
            topicsApprovedAt: p1.topicsApprovedAt,
            phrases: p1.topics?.draft.phrases.map(\.phrase) ?? []
        )
        #expect(ProjectFingerprint(project: p1) == ProjectFingerprint(project: p2))
    }

    @Test func differentProblemApprovedAtChangesFingerprint() {
        let base = ProjectFingerprint(project: makeProjectRecord())
        let later = ProjectFingerprint(project: makeProjectRecord(
            problemApprovedAt: Date(timeIntervalSince1970: 1_700_000_999)
        ))
        #expect(base != later)
    }

    @Test func differentSolutionApprovedAtChangesFingerprint() {
        let base = ProjectFingerprint(project: makeProjectRecord())
        let later = ProjectFingerprint(project: makeProjectRecord(
            solutionApprovedAt: Date(timeIntervalSince1970: 1_700_001_999)
        ))
        #expect(base != later)
    }

    @Test func differentTopicsApprovedAtChangesFingerprint() {
        let base = ProjectFingerprint(project: makeProjectRecord())
        let later = ProjectFingerprint(project: makeProjectRecord(
            topicsApprovedAt: Date(timeIntervalSince1970: 1_700_002_999)
        ))
        #expect(base != later)
    }

    @Test func differentPhrasesChangesFingerprintEvenWhenTimestampsMatch() {
        let base = ProjectFingerprint(project: makeProjectRecord(
            phrases: ["alpha", "beta"]
        ))
        let modified = ProjectFingerprint(project: makeProjectRecord(
            phrases: ["alpha", "GAMMA"]
        ))
        #expect(base != modified)
    }

    @Test func phraseOrderMatters() {
        let a = ProjectFingerprint(project: makeProjectRecord(
            phrases: ["alpha", "beta"]
        ))
        let b = ProjectFingerprint(project: makeProjectRecord(
            phrases: ["beta", "alpha"]
        ))
        #expect(a != b)
    }

    @Test func phrasesWithEmbeddedNewlinesDoNotCollide() {
        // Regression test for hash-delimiter collision.
        // ["a\nb", "c"] and ["a", "b\nc"] both contain the same byte sequence
        // ("a\nb\nc") when naively joined; the hash must distinguish them.
        let a = ProjectFingerprint(project: makeProjectRecord(phrases: ["a\nb", "c"]))
        let b = ProjectFingerprint(project: makeProjectRecord(phrases: ["a", "b\nc"]))
        #expect(a != b)
    }

    @Test func strictnessChangeDoesNotChangeFingerprint() {
        // Strictness is intentionally excluded from the fingerprint — see spec §4.
        var lenient = makeProjectRecord()
        var strict = makeProjectRecord(
            problemApprovedAt: lenient.problemApprovedAt,
            solutionApprovedAt: lenient.solutionApprovedAt,
            topicsApprovedAt: lenient.topicsApprovedAt,
            phrases: lenient.topics?.draft.phrases.map(\.phrase) ?? []
        )
        lenient.quoteSelectionStrictness = QuoteSelectionStrictness.loose.rawValue
        strict.quoteSelectionStrictness  = QuoteSelectionStrictness.strict.rawValue
        #expect(ProjectFingerprint(project: lenient) == ProjectFingerprint(project: strict))
    }

    @Test func nilApprovedAtIsDistinctFromSomeApprovedAt() {
        let unapproved = ProjectFingerprint(project: makeProjectRecord(problemApprovedAt: nil))
        let approved   = ProjectFingerprint(project: makeProjectRecord())
        #expect(unapproved != approved)
    }
}
