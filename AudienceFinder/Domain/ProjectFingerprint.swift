import Foundation
import CryptoKit

/// Captures everything the QuoteSelection LLM step depends on from the project.
/// Used to invalidate the in-memory Reddit-fetch cache held by SearchStageViewModel
/// when the user has edited Problem / Solution / Topics between attempts.
///
/// `quoteSelectionStrictness` is intentionally NOT part of the fingerprint —
/// strictness only changes which prompt file the LLM step loads; the cached
/// Reddit bundles remain valid. That means clicking 'Retry audience selection'
/// after changing strictness re-runs the LLM call with a different prompt
/// against the same data, which is the cheapest possible A/B path.
struct ProjectFingerprint: Sendable, Equatable {
    let problemApprovedAt: Date?
    let solutionApprovedAt: Date?
    let topicsApprovedAt: Date?
    let topicsHash: String

    init(project: ProjectRecord) {
        self.problemApprovedAt = project.problemApprovedAt
        self.solutionApprovedAt = project.solutionApprovedAt
        self.topicsApprovedAt = project.topicsApprovedAt
        self.topicsHash = Self.hash(project.topics?.draft.phrases ?? [])
    }

    /// SHA256 over a length-prefixed encoding of the phrases. The length prefix
    /// guarantees that two different phrase lists cannot serialize to the same
    /// byte sequence even when individual phrases contain newlines or any other
    /// character. Hex-encoded so Equatable comparison is a plain string compare.
    /// Order-sensitive on purpose — phrase order is meaningful to the LLM prompt.
    static func hash(_ phrases: [TopicPhrase]) -> String {
        let joined = phrases
            .map { "\($0.phrase.utf8.count):\($0.phrase)" }
            .joined(separator: "\n")
        let digest = SHA256.hash(data: Data(joined.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
