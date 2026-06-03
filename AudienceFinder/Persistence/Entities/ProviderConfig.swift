import Foundation
import SwiftData

@Model
final class ProviderConfig {
    @Attribute(.unique) var id: UUID = UUID()
    var llmProviderId: String = LLMProviderID.claude.rawValue
    var llmModelId: String = "claude-sonnet-4-6"
    var discoveryProviderId: String = "perplexity"
    var extractionProviderId: String = "redditOAuth"

    /// Per-project strictness for the QuoteSelection LLM filter — one of
    /// `QuoteSelectionStrictness.rawValue`. Default `"balanced"` makes legacy
    /// rows (and rows persisted before this property existed) materialize
    /// without any explicit migration — SwiftData lightweight migration adds
    /// the column with this default.
    var quoteSelectionStrictness: String = QuoteSelectionStrictness.default.rawValue

    var project: Project?

    init(llmProviderId: String = LLMProviderID.claude.rawValue,
         llmModelId: String = "claude-sonnet-4-6") {
        self.id = UUID()
        self.llmProviderId = llmProviderId
        self.llmModelId = llmModelId
    }
}
