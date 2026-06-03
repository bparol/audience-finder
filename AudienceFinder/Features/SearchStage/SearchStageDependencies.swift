import Foundation

struct SearchStageDependencies {
    var loadProject: (UUID) async throws -> ProjectRecord?
    var effectiveUsername: @Sendable (SearchPlatform) async -> String?
    var gatherCandidates: ([TopicPhrase], ProjectRecord, String) async throws -> [ExtractionBundle]
    var selectQuotes: ([ExtractionBundle], ProjectRecord, String?) async throws -> [SelectedQuote]
    var persistRun: (UUID, SearchRunRecord) async throws -> Void
    var loadSearchHistory: (UUID) async throws -> SearchHistoryRecord

    /// Forwarding factory — uses AppContainer's shared services. No wire
    /// recording. Existing call sites use this path before the convenience
    /// init's recorder-aware swap completes.
    static func live(_ container: AppContainer) -> SearchStageDependencies {
        SearchStageDependencies(
            loadProject: { id in try await container.projectService.loadProject(id: id) },
            effectiveUsername: { platform in
                switch platform {
                case .reddit:     return await container.redditAuth.effectiveUsername
                case .hackerNews: return container.hnAccountStore.username
                }
            },
            gatherCandidates: { topics, project, timeWindow in
                let engine: SearchEngine = RedditSearchEngine(
                    discovery: container.discoveryService,
                    extraction: container.extractionService
                )
                return try await engine.gatherCandidates(topics: topics, project: project, timeWindow: timeWindow)
            },
            selectQuotes: { bundles, project, author in
                try await container.quoteSelectionService.select(bundles: bundles,
                                                                  project: project,
                                                                  excludingAuthor: author)
            },
            persistRun: { id, run in try await container.repository.persistSearchRun(projectID: id, run: run) },
            loadSearchHistory: { id in try await container.repository.loadSearchHistory(projectID: id) }
        )
    }

    /// Recorder-aware variant. The engine and LLM registry are constructed
    /// FRESH on every search invocation — reading the Claude API key (Keychain)
    /// each time — so credential changes in Settings take effect on the next
    /// search without requiring the view model to be recreated.
    ///
    /// - Parameter platform: the platform chip selection from `SearchTabView`.
    ///   Drives which native engine is instantiated.
    static func live(_ container: AppContainer,
                     recorder: WireRecorder?,
                     platform: SearchPlatform) async -> SearchStageDependencies {
        guard let recorder else { return live(container) }

        return SearchStageDependencies(
            loadProject: { id in try await container.projectService.loadProject(id: id) },
            effectiveUsername: { platform in
                switch platform {
                case .reddit:     return await container.redditAuth.effectiveUsername
                case .hackerNews: return container.hnAccountStore.username
                }
            },
            gatherCandidates: { topics, project, timeWindow in
                let engine = await container.makeRecorderAwareSearchEngine(recorder: recorder, platform: platform)
                return try await engine.gatherCandidates(topics: topics, project: project, timeWindow: timeWindow)
            },
            selectQuotes: { bundles, project, author in
                let llmRegistry = await container.makeRecorderAwareLLMRegistry(recorder: recorder)
                let quoteSelect = QuoteSelectionService(llmRegistry: llmRegistry, prompts: container.prompts)
                return try await quoteSelect.select(bundles: bundles, project: project, excludingAuthor: author)
            },
            persistRun: { id, run in try await container.repository.persistSearchRun(projectID: id, run: run) },
            loadSearchHistory: { id in try await container.repository.loadSearchHistory(projectID: id) }
        )
    }
}
