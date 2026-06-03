import Foundation

/// Stage 1 of the search pipeline — gathering candidate posts/comments for
/// downstream LLM filtering by `QuoteSelectionService`. Implemented by
/// `RedditSearchEngine` (Discovery + Extraction over Reddit's public JSON)
/// and `HackerNewsSearchEngine` (Algolia search across stories + comments).
protocol SearchEngine: Sendable {
    /// Returns candidate bundles. Caller (the view model) applies the LLM
    /// filter afterward; the engine itself does not invoke QuoteSelection.
    func gatherCandidates(topics: [TopicPhrase],
                          project: ProjectRecord,
                          timeWindow: String) async throws -> [ExtractionBundle]
}
