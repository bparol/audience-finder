import Foundation
import SwiftData

@MainActor
final class AppContainer: ObservableObject {
    let modelContainer: ModelContainer
    let keychain: KeychainStore
    let secrets: SecretsStore
    let repository: any Repository
    let ingestService: MaterialIngestService
    let projectService: ProjectService
    let llmRegistry: LLMProviderRegistry
    let prompts: PromptLibrary
    let conversationService: ConversationService
    let redditClient: RedditAPIClient
    let discoveryService: DiscoveryService
    let extractionService: ExtractionService
    let quoteSelectionService: QuoteSelectionService
    let redditAuth: RedditAuthService
    let cookieJar: RedditCookieJar
    let answerGenerationService: AnswerGenerationService
    let hnAlgoliaClient: HNAlgoliaClient
    let hnActivityService: HNActivityService
    let hnAccountStore: HNAccountStore

    /// Single URLSession shared by every outbound HTTP client in the app. Honors
    /// HTTPS_PROXY / HTTP_PROXY env vars from the scheme so we can route through
    /// Charles without touching the system proxy.
    let httpSession: URLSession

    /// Cached state of whether the Claude key is present in the Keychain.
    /// We do exactly one Keychain read at launch (in `registerClaudeIfKeyPresent`)
    /// and one on each `setClaudeAPIKey` write; SwiftUI views read this @Published
    /// property and never touch the Keychain themselves. This prevents repeated ACL
    /// prompts on unsigned dev builds where SwiftUI re-evaluates dependents many
    /// times per render.
    @Published private(set) var claudeKeyConfigured: Bool = false
    @Published var hnUsername: String?

    /// Field key for the Claude API key inside the SecretsStore blob.
    static let claudeKeyAccount = "claude-api-key"

    init() {
        AppLog.app.info("AppContainer.init starting")
        do {
            self.modelContainer = try PersistenceContainer.makeContainer(mode: .local)
            AppLog.app.info("AppContainer: ModelContainer created (local mode)")
        } catch {
            AppLog.app.error("AppContainer: Failed to create ModelContainer: \(error.localizedDescription, privacy: .public)")
            fatalError("ModelContainer init failed: \(error)")
        }

        self.keychain = KeychainStore()
        self.secrets = SecretsStore(keychain: keychain)
        let localRepo = LocalRepository(container: modelContainer)
        self.repository = localRepo
        self.ingestService = MaterialIngestService(repository: localRepo)
        self.projectService = ProjectService(repository: localRepo, ingest: ingestService)
        self.llmRegistry = LLMProviderRegistry()
        self.prompts = PromptLibrary()
        self.conversationService = ConversationService(repository: localRepo,
                                                        llmRegistry: llmRegistry,
                                                        prompts: prompts)
        let session = ProxyConfig.makeSession()
        self.httpSession = session
        // Build redditAuth FIRST so the RedditAPIClient can pick up the
        // configured handle for its Reddit-spec User-Agent. RedditAuthService
        // reads SecretsStore synchronously on init.
        self.redditAuth = RedditAuthService(secrets: secrets, session: session)
        // CookieJar reads SecretsStore synchronously on init — must come after
        // secrets is assigned above.
        let jar = RedditCookieJar(secrets: secrets)
        self.cookieJar = jar
        let client = RedditAPIClient(
            session: session,
            handle: redditAuth.effectiveUsername,
            cookieProvider: { [jar] in jar.currentCookieHeader() }
        )
        self.redditClient = client
        self.discoveryService = DiscoveryService(client: client)
        self.extractionService = ExtractionService(client: client)
        self.quoteSelectionService = QuoteSelectionService(llmRegistry: llmRegistry, prompts: prompts)
        self.answerGenerationService = AnswerGenerationService(llmRegistry: llmRegistry, prompts: prompts)
        let hnClient = HNAlgoliaClient(session: session, recorder: nil)
        self.hnAlgoliaClient = hnClient
        self.hnActivityService = HNActivityService(client: hnClient)
        let hnStore = HNAccountStore()
        self.hnAccountStore = hnStore
        self.hnUsername = hnStore.username
        AppLog.app.info("AppContainer: services wired (repo, ingest, project, llmRegistry, prompts, conversation, discovery, extraction, quoteSelection, redditAuth, hnActivity)")

        // One-shot cleanup: remove orphaned legacy UserDefaults keys.
        UserDefaults.standard.removeObject(forKey: "audiencefinder.search.engineSelection")
        UserDefaults.standard.removeObject(forKey: "audiencefinder.search.engineProviderId")
        // Note: "perplexity-api-key" is included in SecretsStore.legacyAccounts so it
        // is cleaned up automatically during migration on the first launch under this code.

        // Register Claude if a key is already configured.
        Task { await registerClaudeIfKeyPresent() }
    }

    func registerClaudeIfKeyPresent() async {
        // Skip the Keychain read during XCTest runs — on unsigned dev builds the
        // ACL prompt blocks the test runner ("hung before establishing connection"),
        // turning every CLI `xcodebuild test` into a 5-minute timeout.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            AppLog.app.info("AppContainer.registerClaudeIfKeyPresent — skipped (XCTest environment)")
            claudeKeyConfigured = false
            return
        }

        AppLog.app.info("AppContainer.registerClaudeIfKeyPresent — reading SecretsStore")
        if let key = secrets.value(forKey: Self.claudeKeyAccount), !key.isEmpty {
            let provider = ClaudeLLMProvider(apiKey: key, session: httpSession)
            await llmRegistry.register(provider)
            claudeKeyConfigured = true
            AppLog.app.info("Claude LLM provider registered from SecretsStore (key len=\(key.count, privacy: .public))")
        } else {
            claudeKeyConfigured = false
            AppLog.app.info("No Claude key in SecretsStore")
        }
    }

    func setClaudeAPIKey(_ key: String) async throws {
        AppLog.app.info("AppContainer.setClaudeAPIKey — writing key (len=\(key.count, privacy: .public))")
        try secrets.setValue(key, forKey: Self.claudeKeyAccount)
        let provider = ClaudeLLMProvider(apiKey: key, session: httpSession)
        await llmRegistry.register(provider)
        claudeKeyConfigured = !key.isEmpty
        AppLog.app.info("AppContainer.setClaudeAPIKey — registered Claude provider")
    }

    func setHNUsername(_ name: String?) {
        hnAccountStore.setUsername(name)
        hnUsername = hnAccountStore.username
    }

    /// Builds a recorder-aware SearchEngine for the given platform. Used by
    /// the SearchStageDependencies.live factory. The returned engine is wired
    /// with the same recorder so See Details captures everything.
    func makeRecorderAwareSearchEngine(recorder: WireRecorder,
                                        platform: SearchPlatform) async -> SearchEngine {
        switch platform {
        case .reddit:
            let jar = cookieJar
            let client = RedditAPIClient(
                session: httpSession,
                recorder: recorder,
                handle: redditAuth.effectiveUsername,
                cookieProvider: { [jar] in jar.currentCookieHeader() }
            )
            return RedditSearchEngine(
                discovery: DiscoveryService(client: client),
                extraction: ExtractionService(client: client)
            )
        case .hackerNews:
            let client = HNAlgoliaClient(session: httpSession, recorder: recorder)
            return HackerNewsSearchEngine(client: client)
        }
    }

    /// Builds a separate LLMProviderRegistry with a recorder-aware Claude
    /// provider registered, using the same credential the shared registry
    /// uses. Used by the SearchStageDependencies factory so the Claude
    /// QuoteSelection call's wire data lands in the same WireRecorder as
    /// the search engine.
    func makeRecorderAwareLLMRegistry(recorder: WireRecorder) async -> LLMProviderRegistry {
        let registry = LLMProviderRegistry()
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return registry
        }
        if let key = secrets.value(forKey: Self.claudeKeyAccount), !key.isEmpty {
            let provider = ClaudeLLMProvider(apiKey: key, session: httpSession, recorder: recorder)
            await registry.register(provider)
        }
        return registry
    }
}
