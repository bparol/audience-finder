import Foundation

/// Search engine that uses Reddit's public JSON endpoints. Identical behaviour
/// to what `SearchStageViewModel` was doing inline before the engine
/// abstraction: per-phrase Discovery + per-post Extraction.
actor RedditSearchEngine: SearchEngine {
    private let discovery: DiscoveryService
    private let extraction: ExtractionService

    init(discovery: DiscoveryService, extraction: ExtractionService) {
        self.discovery = discovery
        self.extraction = extraction
    }

    func gatherCandidates(topics: [TopicPhrase],
                          project: ProjectRecord,
                          timeWindow: String) async throws -> [ExtractionBundle] {
        let hits = try await discovery.discover(topics: topics, timeWindow: timeWindow)
        if hits.isEmpty {
            // Match the previous error shape so the existing view-model
            // catch sees the same "no posts" message.
            throw NSError(
                domain: "SearchStage",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Reddit returned no posts for any topic. Try refining the topic phrases."]
            )
        }
        return try await extraction.extract(from: hits)
    }
}
