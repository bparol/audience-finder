import Foundation
import SwiftUI

@MainActor
final class SearchStageViewModel: ObservableObject {
    /// Current (newest) search run for the project.
    @Published var run: SearchRunRecord?
    /// Every past `SearchResult` that doesn't reappear in `run`, deduped by
    /// postID/permalink across all older runs — newest occurrence wins.
    /// Populated by the repository; the view treats each entry as just another
    /// `SearchResultRecord` and renders it with the same card builder.
    @Published var pastResults: [SearchResultRecord] = []
    @Published var isBusy: Bool = false
    @Published var progressNote: String = ""
    @Published var errorText: String?

    /// Cached Reddit-stage result, retained between attempts so a stage-2
    /// failure (LLM rate-limit etc.) can be retried without re-pulling Reddit.
    /// Session-scoped — lost on app restart.
    @Published var pendingFetch: PendingRedditFetch?

    /// The most recent error from the LLM (stage 2) call. Lets the view
    /// distinguish 'stage 2 failed, retry available' from other busy/error
    /// states. Cleared on each runSearch / retryLLMStage entry.
    @Published var lastLLMError: Error?

    /// True iff the view should render the 'Retry audience selection' button.
    var canRetryLLMStage: Bool {
        pendingFetch != nil && lastLLMError != nil && !isBusy
    }

    // MARK: - Unified user-comment cache (single source of truth)

    /// Every user-authored comment we've ever seen, keyed by comment id
    /// (platform-tagged via `Comment.platform`). Filled by EITHER the
    /// user-feed fetch OR the full-thread fetch. Newer data overwrites older
    /// for the same id. All consumers (My last comments sheet, inline replies
    /// under quotes, "Your replies" sections) read from this dict, so an
    /// update from one path is visible everywhere.
    @Published var userCommentsByID: [String: Comment] = [:]
    @Published var feedFetchedAt: Date?
    @Published var feedUsername: String?

    @Published var threadContexts: [String: RedditThreadContext] = [:]
    @Published var isLoadingUserActivity: Bool = false
    @Published var loadingThreadIDs: Set<String> = []
    @Published var activityError: String?

    /// Per-project saved/watched threads. Persisted to UserDefaults under a
    /// per-project key so favourites in one project don't bleed into another.
    @Published var favorites: [SearchResultRecord] = []

    /// Per-project set of thread postIDs the user has collapsed. Survives
    /// re-runs and app restarts so a result you've dismissed stays dismissed.
    @Published var collapsedThreadPostIDs: Set<String> = []

    /// Per-project set of search-tab sections the user has collapsed at the
    /// section level. Members: "current" and/or "past". Both sections default
    /// to expanded; the user can collapse either independently. Persisted so
    /// section state survives app restarts.
    @Published var collapsedSections: Set<String> = []

    /// Per-project set of postIDs the user has explicitly marked resolved.
    /// Drives Hide-resolved filtering and the "done" card treatment. Manual
    /// only — replying to every quote no longer auto-resolves a thread.
    @Published var resolvedPostIDs: Set<String> = []

    /// Per-project map of explicit collapse overrides for individual quotes
    /// and synthetic-parent rows. Keyed by a string (UUID for SelectedQuote.id,
    /// Reddit base36 id for synthetic parents). Absent = use default; true =
    /// explicitly collapsed; false = explicitly expanded. Persisted so user
    /// choices survive runs + launches.
    @Published var quoteCollapseOverride: [String: Bool] = [:]

    // Answer generation (per quote)
    @Published var generatedAnswers: [UUID: String] = [:]
    @Published var generatingAnswerIDs: Set<UUID> = []
    /// Explicit overrides for the "Mention product" toggle. Default is `true`
    /// when no entry exists for a quote id.
    @Published var mentionProductByQuote: [UUID: Bool] = [:]
    @Published var lengthByQuote: [UUID: AnswerLength] = [:]
    @Published var toneByQuote: [UUID: AnswerTone] = [:]
    /// Per-quote selection of saved project phrases the next Generate call
    /// should weave into the reply. Cleared automatically after a successful
    /// generation so the next "Regenerate" doesn't accidentally re-apply them.
    @Published var selectedPhraseIDsByQuote: [UUID: Set<UUID>] = [:]

    func mentionProduct(for quote: SelectedQuote) -> Bool {
        mentionProductByQuote[quote.id] ?? true
    }

    func setMentionProduct(_ on: Bool, for quote: SelectedQuote) {
        mentionProductByQuote[quote.id] = on
    }

    func length(for quote: SelectedQuote) -> AnswerLength {
        lengthByQuote[quote.id] ?? .medium
    }

    func setLength(_ length: AnswerLength, for quote: SelectedQuote) {
        lengthByQuote[quote.id] = length
    }

    func tone(for quote: SelectedQuote) -> AnswerTone {
        toneByQuote[quote.id] ?? .conversational
    }

    func setTone(_ tone: AnswerTone, for quote: SelectedQuote) {
        toneByQuote[quote.id] = tone
    }

    func selectedPhraseIDs(for quote: SelectedQuote) -> Set<UUID> {
        selectedPhraseIDsByQuote[quote.id] ?? []
    }

    func togglePhrase(_ phraseID: UUID, for quote: SelectedQuote) {
        var current = selectedPhraseIDsByQuote[quote.id] ?? []
        if current.contains(phraseID) {
            current.remove(phraseID)
        } else {
            current.insert(phraseID)
        }
        selectedPhraseIDsByQuote[quote.id] = current.isEmpty ? nil : current
    }

    func clearSelectedPhrases(for quote: SelectedQuote) {
        selectedPhraseIDsByQuote.removeValue(forKey: quote.id)
    }

    /// The most recent wire-level capture (Reddit + LLM) for the See Details
    /// modal. Populated by runSearch and retryLLMStage on completion (success
    /// or failure). Nil before the first attempt of the session.
    @Published private(set) var lastWireCapture: WireRunCapture?

    /// Owned recorder, mutated by the recorder-aware services. Lifetime is the
    /// view model's. Constructed before the dependencies bag so the bag's
    /// service chain can be wired to record into this instance.
    private let wireRecorder = WireRecorder()

    let projectID: UUID
    private let container: AppContainer
    private var dependencies: SearchStageDependencies
    /// True when this VM was created via the convenience init with live app
    /// services. False when custom deps were injected (tests). Only the live
    /// path rebuilds recorder-aware deps on each `runSearch` call.
    private let usesLiveDependencies: Bool

    private static let cacheKey = "audiencefinder.user-comments-cache"
    private static let legacyCacheKey = "audiencefinder.reddit.user-comments-cache"

    convenience init(projectID: UUID, container: AppContainer) {
        self.init(projectID: projectID, container: container, dependencies: .live(container), live: true)
        // Recorder-aware dependencies are installed lazily via runSearch(platform:),
        // which rebuilds them each invocation with the correct platform.
    }

    init(projectID: UUID, container: AppContainer, dependencies: SearchStageDependencies, live: Bool = false) {
        self.projectID = projectID
        self.container = container
        self.dependencies = dependencies
        self.usesLiveDependencies = live
        // Restore cache from disk so reply detection + default-collapse work
        // before the user clicks Refresh on a fresh launch.
        let restored = Self.loadCache()
        self.userCommentsByID = restored?.comments ?? [:]
        self.feedFetchedAt = restored?.feedFetchedAt
        self.feedUsername = restored?.feedUsername
        self.favorites = Self.loadFavorites(projectID: projectID)
        self.collapsedThreadPostIDs = Self.loadCollapsedThreads(projectID: projectID)
        self.collapsedSections = Self.loadCollapsedSections(projectID: projectID)
        self.resolvedPostIDs = Self.loadResolvedPostIDs(projectID: projectID)
        self.quoteCollapseOverride = Self.loadQuoteCollapseOverride(projectID: projectID)
        self.threadContexts = Self.loadThreadContexts(projectID: projectID)
    }

    // MARK: - Thread context persistence

    private static func threadContextsKey(projectID: UUID) -> String {
        "audiencefinder.threadContexts.\(projectID.uuidString)"
    }

    private static func loadThreadContexts(projectID: UUID) -> [String: RedditThreadContext] {
        guard let data = UserDefaults.standard.data(forKey: threadContextsKey(projectID: projectID)) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: RedditThreadContext].self, from: data)) ?? [:]
    }

    private func persistThreadContexts() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(threadContexts) {
            UserDefaults.standard.set(data, forKey: Self.threadContextsKey(projectID: projectID))
        }
    }

    // MARK: - Quote collapse override (persisted)

    private static func quoteCollapseKey(projectID: UUID) -> String {
        "audiencefinder.quoteCollapse.\(projectID.uuidString)"
    }

    private static func loadQuoteCollapseOverride(projectID: UUID) -> [String: Bool] {
        guard let data = UserDefaults.standard.data(forKey: quoteCollapseKey(projectID: projectID)) else { return [:] }
        return (try? JSONDecoder().decode([String: Bool].self, from: data)) ?? [:]
    }

    private func persistQuoteCollapseOverride() {
        if let data = try? JSONEncoder().encode(quoteCollapseOverride) {
            UserDefaults.standard.set(data, forKey: Self.quoteCollapseKey(projectID: projectID))
        }
    }

    func isCollapsed(quoteKey: String, defaultCollapsed: Bool) -> Bool {
        quoteCollapseOverride[quoteKey] ?? defaultCollapsed
    }

    func toggleCollapse(for key: String, defaultCollapsed: Bool) {
        let current = isCollapsed(quoteKey: key, defaultCollapsed: defaultCollapsed)
        quoteCollapseOverride[key] = !current
        persistQuoteCollapseOverride()
    }

    // MARK: - Thread collapse persistence

    private static func collapsedThreadsKey(projectID: UUID) -> String {
        "audiencefinder.collapsedThreads.\(projectID.uuidString)"
    }

    private static func loadCollapsedThreads(projectID: UUID) -> Set<String> {
        guard let data = UserDefaults.standard.data(forKey: collapsedThreadsKey(projectID: projectID)) else { return [] }
        return (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    private func persistCollapsedThreads() {
        if let data = try? JSONEncoder().encode(collapsedThreadPostIDs) {
            UserDefaults.standard.set(data, forKey: Self.collapsedThreadsKey(projectID: projectID))
        }
    }

    func isThreadCollapsed(_ result: SearchResultRecord) -> Bool {
        collapsedThreadPostIDs.contains(result.postID)
    }

    func toggleThreadCollapsed(_ result: SearchResultRecord) {
        if collapsedThreadPostIDs.contains(result.postID) {
            collapsedThreadPostIDs.remove(result.postID)
        } else {
            collapsedThreadPostIDs.insert(result.postID)
        }
        persistCollapsedThreads()
    }

    // MARK: - Section collapse persistence (Current / Past)

    private static func collapsedSectionsKey(projectID: UUID) -> String {
        "audiencefinder.collapsedSections.\(projectID.uuidString)"
    }

    private static func loadCollapsedSections(projectID: UUID) -> Set<String> {
        guard let data = UserDefaults.standard.data(forKey: collapsedSectionsKey(projectID: projectID)) else { return [] }
        return (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    private func persistCollapsedSections() {
        if let data = try? JSONEncoder().encode(collapsedSections) {
            UserDefaults.standard.set(data, forKey: Self.collapsedSectionsKey(projectID: projectID))
        }
    }

    func isSectionCollapsed(_ id: String) -> Bool {
        collapsedSections.contains(id)
    }

    func toggleSectionCollapsed(_ id: String) {
        if collapsedSections.contains(id) {
            collapsedSections.remove(id)
        } else {
            collapsedSections.insert(id)
        }
        persistCollapsedSections()
    }

    // MARK: - Manual resolved state (per postID)

    private static func resolvedPostIDsKey(projectID: UUID) -> String {
        "audiencefinder.resolvedPostIDs.\(projectID.uuidString)"
    }

    private static func loadResolvedPostIDs(projectID: UUID) -> Set<String> {
        guard let data = UserDefaults.standard.data(forKey: resolvedPostIDsKey(projectID: projectID)) else { return [] }
        return (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    private func persistResolvedPostIDs() {
        if let data = try? JSONEncoder().encode(resolvedPostIDs) {
            UserDefaults.standard.set(data, forKey: Self.resolvedPostIDsKey(projectID: projectID))
        }
    }

    func isResolved(_ result: SearchResultRecord) -> Bool {
        resolvedPostIDs.contains(result.postID)
    }

    func toggleResolved(_ result: SearchResultRecord) {
        if resolvedPostIDs.contains(result.postID) {
            resolvedPostIDs.remove(result.postID)
        } else {
            resolvedPostIDs.insert(result.postID)
        }
        persistResolvedPostIDs()
    }

    // MARK: - Favourites

    private static func favoritesKey(projectID: UUID) -> String {
        "audiencefinder.favorites.\(projectID.uuidString)"
    }

    private static func loadFavorites(projectID: UUID) -> [SearchResultRecord] {
        guard let data = UserDefaults.standard.data(forKey: favoritesKey(projectID: projectID)) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SearchResultRecord].self, from: data)) ?? []
    }

    private func persistFavorites() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(favorites) {
            UserDefaults.standard.set(data, forKey: Self.favoritesKey(projectID: projectID))
        }
    }

    func isFavorited(_ result: SearchResultRecord) -> Bool {
        favorites.contains(where: { $0.postID == result.postID })
    }

    func toggleFavorite(_ result: SearchResultRecord) {
        if let idx = favorites.firstIndex(where: { $0.postID == result.postID }) {
            favorites.remove(at: idx)
            AppLog.ui.info("SearchStageVM: ★ removed '\(result.postID, privacy: .public)' from favourites")
        } else {
            favorites.insert(result, at: 0)        // newest favourites first
            AppLog.ui.info("SearchStageVM: ★ added '\(result.postID, privacy: .public)' to favourites")
        }
        persistFavorites()
    }

    func removeFavorite(postID: String) {
        favorites.removeAll(where: { $0.postID == postID })
        persistFavorites()
    }

    struct CacheEnvelope: Codable {
        let comments: [String: Comment]
        let feedFetchedAt: Date?
        let feedUsername: String?
    }

    private struct LegacyCacheEnvelope: Codable {
        let comments: [String: LegacyRedditComment]
        let feedFetchedAt: Date?
        let feedUsername: String?

        struct LegacyRedditComment: Codable {
            let id: String
            let author: String?
            let body: String
            let score: Int
            let createdUTC: Date
            let permalink: String?
            let parentID: String?
            let linkID: String?
        }
    }

    private static func loadCache(from defaults: UserDefaults = .standard) -> CacheEnvelope? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = defaults.data(forKey: cacheKey) {
            return try? decoder.decode(CacheEnvelope.self, from: data)
        }
        if let data = defaults.data(forKey: legacyCacheKey),
           let legacy = try? decoder.decode(LegacyCacheEnvelope.self, from: data) {
            let migratedComments: [String: Comment] = legacy.comments.mapValues { old in
                Comment(
                    id: old.id,
                    platform: .reddit,
                    author: old.author,
                    body: old.body,
                    score: old.score,
                    createdUTC: old.createdUTC,
                    permalink: old.permalink,
                    parentID: old.parentID,
                    threadID: old.linkID
                )
            }
            let envelope = CacheEnvelope(
                comments: migratedComments,
                feedFetchedAt: legacy.feedFetchedAt,
                feedUsername: legacy.feedUsername
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let blob = try? encoder.encode(envelope) {
                defaults.set(blob, forKey: cacheKey)
            }
            defaults.removeObject(forKey: legacyCacheKey)
            return envelope
        }
        return nil
    }

    #if DEBUG
    /// Test-visible parameterized version of `loadCache`. Same semantics; allows
    /// migration tests to use an isolated UserDefaults suite instead of `.standard`.
    static func testLoadCacheMigrating(from defaults: UserDefaults) -> CacheEnvelope? {
        loadCache(from: defaults)
    }
    #endif

    private func persistCache() {
        let envelope = CacheEnvelope(
            comments: userCommentsByID,
            feedFetchedAt: feedFetchedAt,
            feedUsername: feedUsername
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(envelope) {
            UserDefaults.standard.set(data, forKey: Self.cacheKey)
        }
    }

    // MARK: - Reply lookups (derive from cache)

    /// True when the user has any cached comment under this thread.
    func hasUserReplied(in result: SearchResultRecord) -> Bool {
        userCommentsByID.values.contains {
            $0.platform == result.platform && $0.threadID == result.postID
        }
    }

    /// True when the user has at least one reply targeting EVERY Claude-selected
    /// quote on the thread. Drives the thread-level green seal badge: it means
    /// "you've addressed every audience voice Claude surfaced here".
    /// Empty-quote threads (rare) return false — there's nothing to address.
    func allQuotesAnswered(in result: SearchResultRecord) -> Bool {
        guard !result.quotes.isEmpty else { return false }
        return result.quotes.allSatisfy { quote in
            !userReplies(replyingTo: quote.itemID, in: result).isEmpty
        }
    }

    /// All cached user comments under a given thread, newest first.
    func userReplies(in result: SearchResultRecord) -> [Comment] {
        userCommentsByID.values
            .filter { $0.platform == result.platform && $0.threadID == result.postID }
            .sorted(by: { $0.createdUTC > $1.createdUTC })
    }

    /// User replies whose `parentID` matches a specific quote — shown inline
    /// directly under that quote.
    func userReplies(replyingTo parentRedditID: String, in result: SearchResultRecord) -> [Comment] {
        userReplies(in: result).filter { $0.parentID == parentRedditID }
    }

    /// User replies in this thread whose parent isn't one of the displayed
    /// quotes — we render them as synthetic parent+reply rows so the user can
    /// always see what they replied to.
    func orphanedUserReplies(in result: SearchResultRecord) -> [Comment] {
        let displayedQuoteIDs = Set(result.quotes.map(\.itemID))
        return userReplies(in: result).filter { reply in
            guard let p = reply.parentID else { return true }
            return !displayedQuoteIDs.contains(p)
        }
    }

    /// Looks up a comment by id in whatever full-thread tree we've cached for
    /// this thread (via "Load thread context"). Nil when no thread context has
    /// been loaded yet, or the parent isn't in the fetched comments.
    func findComment(id: String, in result: SearchResultRecord) -> Comment? {
        threadContexts[result.postID]?.allComments.first(where: { $0.id == id })
    }

    /// Returns a synthetic SelectedQuote representing the thread's original
    /// post. Used when rendering the post body for context even though Claude
    /// didn't pick it as audience voice. Stable UUID derived from postID so
    /// per-quote VM state (collapse, generated answer, length/tone) survives
    /// re-renders and launches.
    func syntheticPostQuote(for result: SearchResultRecord) -> SelectedQuote {
        let body = result.postBody.isEmpty ? result.title : "\(result.title)\n\n\(result.postBody)"
        return SelectedQuote(
            id: .stable(from: "post-quote-" + result.postID),
            kind: .post,
            itemID: result.postID,
            author: result.postAuthor,
            body: body,
            permalink: result.permalink,
            score: result.score,
            rationale: "",                    // no Claude rationale; rationaleCallout skips empty
            matchedTopic: result.matchedTopic,
            createdUTC: result.postCreatedUTC
        )
    }

    /// All cached user comments, newest first — for the My-last-comments sheet.
    var allCachedUserComments: [Comment] {
        userCommentsByID.values.sorted(by: { $0.createdUTC > $1.createdUTC })
    }

    func load() async {
        AppLog.ui.info("SearchStageVM.load() — projectID=\(self.projectID.uuidString, privacy: .public)")
        await reloadHistory()
    }

    /// Single fetch path for `run` + `pastResults` so the view never sees a torn
    /// state where current is fresh but past is stale.
    private func reloadHistory() async {
        do {
            let history = try await dependencies.loadSearchHistory(projectID)
            self.run = history.current
            self.pastResults = history.past
            AppLog.ui.info("SearchStageVM.reloadHistory — current=\(history.current?.results.count ?? 0, privacy: .public) past=\(history.past.count, privacy: .public)")
        } catch {
            errorText = error.localizedDescription
            AppLog.ui.error("SearchStageVM.reloadHistory failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func runSearch(timeWindow: String = "year", platform: SearchPlatform = .reddit) async {
        guard !isBusy else { return }
        isBusy = true
        errorText = nil
        lastLLMError = nil
        pendingFetch = nil
        await wireRecorder.resetAll()
        lastWireCapture = nil
        defer { isBusy = false; progressNote = "" }

        // Rebuild recorder-aware dependencies for this invocation's platform
        // (live path only — injected test deps are left unchanged).
        if usesLiveDependencies {
            let recorderAwareDeps = await SearchStageDependencies.live(container, recorder: wireRecorder, platform: platform)
            self.dependencies = recorderAwareDeps
        }

        do {
            guard let project = try await dependencies.loadProject(projectID) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            let topics = project.topics?.draft.phrases ?? []
            guard !topics.isEmpty else {
                errorText = "No approved topics — go back to the Topics tab and approve a list first."
                lastWireCapture = await wireRecorder.snapshot()
                return
            }
            AppLog.ui.info("SearchStageVM: stage1 start project=\(self.projectID.uuidString, privacy: .public) platform=\(platform.rawValue, privacy: .public)")
            let bundles = try await runStage1(project: project, topics: topics, timeWindow: timeWindow)
            AppLog.ui.info("SearchStageVM: stage1 ok bundles=\(bundles.count, privacy: .public)")

            // Stash the cache BEFORE attempting stage 2 so a stage-2 throw
            // leaves it available for retryLLMStage().
            pendingFetch = PendingRedditFetch(
                bundles: bundles,
                projectFingerprint: ProjectFingerprint(project: project),
                fetchedAt: Date()
            )

            try await runLLMStageAndPersist(project: project, bundles: bundles)
        } catch {
            if pendingFetch == nil {
                AppLog.ui.error("SearchStageVM: stage1 failed: \(error.localizedDescription, privacy: .public)")
            }
            errorText = error.localizedDescription
        }
        // Snapshot whatever was recorded — success or failure — so See Details
        // shows the user what just happened.
        lastWireCapture = await wireRecorder.snapshot()
    }

    /// Re-run only the LLM stage against the cached Reddit bundles. Visible to the
    /// view as the 'Retry audience selection' button.
    func retryLLMStage() async {
        guard !isBusy, let cache = pendingFetch else { return }
        isBusy = true
        errorText = nil
        lastLLMError = nil
        await wireRecorder.resetLLM()
        defer { isBusy = false; progressNote = "" }

        do {
            guard let project = try await dependencies.loadProject(projectID) else {
                throw RepositoryError.projectNotFound(projectID)
            }

            let currentFingerprint = ProjectFingerprint(project: project)
            if cache.projectFingerprint != currentFingerprint {
                AppLog.ui.info("SearchStageVM: fingerprint mismatch — invalidating cache")
                pendingFetch = nil
                errorText = "The Problem, Solution, or Topics changed since the last fetch — please re-run from scratch."
                lastWireCapture = await wireRecorder.snapshot()
                return
            }

            AppLog.ui.info("SearchStageVM: retry stage2 bundles=\(cache.bundles.count, privacy: .public)")
            try await runLLMStageAndPersist(project: project, bundles: cache.bundles)
        } catch {
            errorText = error.localizedDescription
        }
        lastWireCapture = await wireRecorder.snapshot()
    }

    private func runStage1(project: ProjectRecord,
                            topics: [TopicPhrase],
                            timeWindow: String) async throws -> [ExtractionBundle] {
        progressNote = "Gathering candidates for \(topics.count) topic\(topics.count == 1 ? "" : "s")…"
        let bundles = try await dependencies.gatherCandidates(topics, project, timeWindow)
        AppLog.ui.info("SearchStageVM: stage1 → \(bundles.count, privacy: .public) bundle(s)")
        return bundles
    }

    private func runLLMStageAndPersist(project: ProjectRecord,
                                       bundles: [ExtractionBundle]) async throws {
        progressNote = "Selecting audience voice…"
        AppLog.ui.info("SearchStageVM: stage2 start bundles=\(bundles.count, privacy: .public) strictness=\(project.quoteSelectionStrictness, privacy: .public)")
        do {
            let currentPlatform = bundles.first?.post.platform ?? .reddit
            let quotes = try await dependencies.selectQuotes(
                bundles,
                project,
                await dependencies.effectiveUsername(currentPlatform)
            )
            AppLog.ui.info("SearchStageVM: stage2 ok quotes=\(quotes.count, privacy: .public)")
            let record = Self.makeRunRecord(bundles: bundles, selectedQuotes: quotes)
            progressNote = "Saving…"
            try await dependencies.persistRun(projectID, record)
            // Successful end-to-end → drop the cache and refresh history.
            pendingFetch = nil
            await reloadHistory()
        } catch {
            AppLog.ui.error("SearchStageVM: stage2 failed: \(error.localizedDescription, privacy: .public)")
            // Set lastLLMError so the view's `canRetryLLMStage` flips on. The
            // caller's catch owns `errorText` so a single write site decides
            // the user-visible message — making it safe for future code to
            // attach a more specific message before re-throwing.
            lastLLMError = error
            throw error
        }
    }

    // MARK: - Answer generation

    func generateAnswer(for quote: SelectedQuote, in result: SearchResultRecord, phrases: [String] = []) async {
        guard !generatingAnswerIDs.contains(quote.id) else { return }
        generatingAnswerIDs.insert(quote.id)
        defer { generatingAnswerIDs.remove(quote.id) }
        do {
            guard let project = try await container.projectService.loadProject(id: projectID) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            let text = try await container.answerGenerationService.generate(
                quote: quote,
                threadTitle: result.title,
                project: project,
                mentionProduct: mentionProduct(for: quote),
                length: length(for: quote),
                tone: tone(for: quote),
                phrases: phrases
            )
            generatedAnswers[quote.id] = text
            // Phrases are a one-shot intent: the user picked them to bias this
            // specific draft. Reset so the next Regenerate starts clean and the
            // "(N)" counter on the picker reflects nothing carried over.
            clearSelectedPhrases(for: quote)
            AppLog.ui.info("SearchStageVM: generated answer for quote=\(quote.id.uuidString, privacy: .public) len=\(text.count, privacy: .public) phrasesUsed=\(phrases.count, privacy: .public)")
        } catch {
            errorText = error.localizedDescription
            AppLog.ui.error("SearchStageVM.generateAnswer failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Activity fetches that feed the cache

    /// Fetches the user's most recent ~100 comments from every platform present
    /// in the project's search history and upserts them into the unified cache.
    /// Any other surface that reads from the cache picks up the changes
    /// automatically via @Published.
    func loadUserActivity() async {
        isLoadingUserActivity = true
        activityError = nil
        defer { isLoadingUserActivity = false }

        let platforms = platformsInProjectHistory()
        var fetched: [Comment] = []
        var errors: [String] = []

        if platforms.contains(.reddit) {
            if let username = container.redditAuth.effectiveUsername {
                do {
                    let comments = try await container.redditClient.fetchUserComments(username: username, limit: 100)
                    fetched += comments
                } catch {
                    errors.append("Reddit: \(error.localizedDescription)")
                }
            } else {
                errors.append("Reddit: set your username in Settings → Connections → Reddit.")
            }
        }
        if platforms.contains(.hackerNews) {
            if let username = container.hnAccountStore.username {
                do {
                    let comments = try await container.hnActivityService.fetchRecentComments(username: username, limit: 100)
                    fetched += comments
                } catch {
                    errors.append("Hacker News: \(error.localizedDescription)")
                }
            } else {
                errors.append("Hacker News: set your username in Settings → Connections → Hacker News.")
            }
        }

        for c in fetched { userCommentsByID[c.id] = c }
        if !fetched.isEmpty {
            feedFetchedAt = Date()
            // feedUsername is informational; prefer the Reddit handle if present,
            // else the HN username, else nil.
            feedUsername = container.redditAuth.effectiveUsername ?? container.hnAccountStore.username
            persistCache()
            AppLog.ui.info("SearchStageVM: upserted \(fetched.count, privacy: .public) user comments from feed — cache now \(self.userCommentsByID.count, privacy: .public) entries")
        }
        activityError = errors.isEmpty ? nil : errors.joined(separator: "\n")
        if !errors.isEmpty {
            AppLog.ui.error("SearchStageVM.loadUserActivity errors: \(errors.joined(separator: "; "), privacy: .public)")
        }
    }

    /// True when at least one platform that appears in the project's search
    /// history has a configured username — i.e. the refresh button would do
    /// something useful.
    var canRefreshActivity: Bool {
        let platforms = platformsInProjectHistory()
        if platforms.contains(.reddit), container.redditAuth.effectiveUsername != nil { return true }
        if platforms.contains(.hackerNews), container.hnAccountStore.username != nil { return true }
        return false
    }

    func platformsInProjectHistory() -> Set<SearchPlatform> {
        var set: Set<SearchPlatform> = []
        if let current = run {
            set.formUnion(current.results.map(\.platform))
        }
        set.formUnion(pastResults.map(\.platform))
        if set.isEmpty {
            // No history yet — fall back to the chip's persisted platform so a
            // fresh project can refresh activity meaningfully.
            let chipPlatform = UserDefaults.standard
                .string(forKey: "audiencefinder.search.lastPlatform")
                .flatMap(SearchPlatform.init(rawValue:)) ?? .reddit
            set.insert(chipPlatform)
        }
        return set
    }

    /// Fetches the full comment tree for a thread, stores it for context, and
    /// upserts any user-authored comments found there into the unified cache.
    func loadThreadContext(for result: SearchResultRecord) async {
        guard result.platform == .reddit else {
            AppLog.ui.info("loadThreadContext: skipped for non-Reddit platform (\(result.platform.rawValue, privacy: .public))")
            return
        }
        guard !loadingThreadIDs.contains(result.postID) else { return }
        loadingThreadIDs.insert(result.postID)
        activityError = nil
        defer { loadingThreadIDs.remove(result.postID) }
        do {
            let allComments = try await container.redditClient.fetchFullThread(
                postID: result.postID, subreddit: result.sourceLabel
            )
            threadContexts[result.postID] = RedditThreadContext(
                postID: result.postID,
                fetchedAt: Date(),
                allComments: allComments
            )
            persistThreadContexts()

            // Normalize both sides of the comparison so casing, leading "u/" or
            // "/u/", and surrounding whitespace don't cause the upsert to miss
            // a comment we actually authored.
            let rawUsername = container.redditAuth.effectiveUsername ?? "(nil)"
            let username = Self.normalizeRedditHandle(container.redditAuth.effectiveUsername)
            AppLog.ui.info("SearchStageVM: refresh — effectiveUsername raw='\(rawUsername, privacy: .public)' normalized='\(username ?? "(nil)", privacy: .public)'")
            // Surface any comments whose author is even a substring match
            // for the configured username — proves whether the response
            // contains anything close to us at all, and shows the exact
            // string Reddit returned so we can fix the comparison if it
            // doesn't match byte-for-byte.
            if let u = username {
                let nearMatches = allComments.filter { c in
                    guard let a = c.author?.lowercased() else { return false }
                    return a.contains(u) || u.contains(a)
                }
                AppLog.ui.info("SearchStageVM: refresh — found \(nearMatches.count, privacy: .public) near-match author(s):")
                for c in nearMatches.prefix(10) {
                    AppLog.ui.info("SearchStageVM:   near-match id=\(c.id, privacy: .public) author='\(c.author ?? "(nil)", privacy: .public)' parentID='\(c.parentID ?? "(nil)", privacy: .public)' threadID='\(c.threadID ?? "(nil)", privacy: .public)'")
                }
            }
            var upserted = 0
            if let u = username {
                for c in allComments where Self.normalizeRedditHandle(c.author) == u {
                    userCommentsByID[c.id] = c   // upsert — fresh data from the actual thread
                    upserted += 1
                    AppLog.ui.info("SearchStageVM:   MATCH id=\(c.id, privacy: .public) author='\(c.author ?? "(nil)", privacy: .public)' parentID='\(c.parentID ?? "(nil)", privacy: .public)'")
                }
                if upserted > 0 { persistCache() }
            }
            AppLog.ui.info("SearchStageVM: refresh — upserted=\(upserted, privacy: .public)")
            // Diagnostic: URL + thread title + list of root-level comment authors
            // so we can quickly tell from the log whether a just-posted reply
            // made it into the JSON snapshot Reddit returned (vs Reddit's CDN
            // serving stale data).
            // Root-level = directly attached to the post. After our decoder
            // strips Reddit's t1_/t3_ typed prefixes the parentID is the bare
            // id, so root-level is parentID == result.postID. (Previously this
            // looked for a "t3_" prefix that no longer exists post-decode.)
            let rootAuthors = allComments
                .filter { $0.parentID == result.postID }
                .map { $0.author ?? "(deleted)" }
            let fetchedURL = RedditAPIClient.fullThreadURL(subreddit: result.sourceLabel, postID: result.postID)?.absoluteString ?? "?"
            AppLog.ui.info("SearchStageVM: thread '\(result.title, privacy: .public)' (\(result.postID, privacy: .public)) — \(allComments.count, privacy: .public) total, \(rootAuthors.count, privacy: .public) root, upserted \(upserted, privacy: .public)")
            AppLog.ui.info("SearchStageVM: GET \(fetchedURL, privacy: .public)")
            AppLog.ui.info("SearchStageVM: root authors: [\(rootAuthors.joined(separator: ", "), privacy: .public)]")
        } catch {
            activityError = error.localizedDescription
            AppLog.ui.error("SearchStageVM.loadThreadContext failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Groups selected quotes back to their parent post; preserves bundle order so the
    /// list mirrors the discovery order. Posts with zero kept quotes are omitted.
    static func makeRunRecord(bundles: [ExtractionBundle],
                              selectedQuotes: [SelectedQuote]) -> SearchRunRecord {
        var quotesByPostID: [String: [SelectedQuote]] = [:]
        for b in bundles {
            var bucket: [SelectedQuote] = []
            for q in selectedQuotes {
                if q.kind == .post && q.itemID == b.post.id {
                    bucket.append(q)
                } else if q.kind == .comment, b.comments.contains(where: { $0.id == q.itemID }) {
                    bucket.append(q)
                }
            }
            if !bucket.isEmpty {
                quotesByPostID[b.post.id] = bucket
            }
        }

        var results: [SearchResultRecord] = []
        for b in bundles {
            let bucket = quotesByPostID[b.post.id] ?? []
            if bucket.isEmpty {
                AppLog.ui.info("SearchStageVM.makeRunRecord: DROP post '\(b.post.id, privacy: .public)' \(b.post.sourceLabel, privacy: .public) — Claude kept 0 quotes from it")
                continue
            }
            AppLog.ui.info("SearchStageVM.makeRunRecord: KEEP post '\(b.post.id, privacy: .public)' \(b.post.sourceLabel, privacy: .public) → \(bucket.count, privacy: .public) quote(s)")
            results.append(SearchResultRecord(
                id: UUID(),
                platform: b.post.platform,
                postID: b.post.id,
                sourceLabel: b.post.sourceLabel,
                title: b.post.title,
                permalink: b.post.permalink,
                score: b.post.score,
                numComments: b.post.numComments,
                postBody: b.post.selftext,
                postAuthor: b.post.author,
                postCreatedUTC: b.post.createdUTC,
                matchedTopic: b.matchedTopic,
                quotes: bucket
            ))
        }
        AppLog.ui.info("SearchStageVM.makeRunRecord: built run with \(results.count, privacy: .public) thread(s) from \(bundles.count, privacy: .public) bundle(s)")
        return SearchRunRecord(id: UUID(), ranAt: Date(), results: results)
    }

    /// Normalize a Reddit handle for case-insensitive equality. Strips
    /// surrounding whitespace, a leading "u/" or "/u/" prefix, and a
    /// leading "@" if present. Returns nil for empty/nil input.
    static func normalizeRedditHandle(_ raw: String?) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !s.isEmpty else { return nil }
        if s.hasPrefix("/u/") { s.removeFirst(3) }
        else if s.hasPrefix("u/") { s.removeFirst(2) }
        if s.hasPrefix("@") { s.removeFirst() }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}
