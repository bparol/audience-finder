import Testing
import Foundation
@testable import AudienceFinder

@MainActor
@Suite("SearchStageViewModel — two-stage flow")
struct SearchStageViewModelTests {

    private static func makePhrase(_ s: String) -> TopicPhrase {
        TopicPhrase(phrase: s, rationale: "", isCustom: false)
    }

    private static func makeProject(
        id: UUID = UUID(),
        topicsApprovedAt: Date? = Date(timeIntervalSince1970: 1_700_000_000),
        phrases: [String] = ["moderate alcohol"],
        strictness: QuoteSelectionStrictness = .balanced
    ) -> ProjectRecord {
        ProjectRecord(
            id: id,
            name: "P",
            createdAt: Date(),
            updatedAt: Date(),
            stage: .search,
            inputDescription: nil,
            materials: [],
            problem: nil,
            problemApprovedAt: Date(timeIntervalSince1970: 1_700_000_000),
            solution: nil,
            solutionApprovedAt: Date(timeIntervalSince1970: 1_700_000_000),
            topics: TopicsRecord(
                id: UUID(),
                draft: TopicsDraft(phrases: phrases.map { makePhrase($0) }),
                approvedAt: topicsApprovedAt
            ),
            topicsApprovedAt: topicsApprovedAt,
            latestSearch: nil,
            llmProviderId: LLMProviderID.claude.rawValue,
            llmModelId: "claude-sonnet-4-6",
            quoteSelectionStrictness: strictness.rawValue
        )
    }

    private static func makeBundle() -> ExtractionBundle {
        ExtractionBundle(
            post: Post(
                id: "abc",
                platform: .reddit,
                sourceLabel: "loseit",
                title: "title",
                author: "u",
                selftext: "body",
                permalink: "/r/loseit/comments/abc/",
                score: 1,
                numComments: 0,
                createdUTC: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            matchedTopic: "moderate alcohol",
            comments: []
        )
    }

    /// Reference-typed counter mutable from `@Sendable` closures.
    final class CallCounter: @unchecked Sendable {
        var count: Int = 0
        func increment() { count += 1 }
    }

    /// Lets test closures see mutations to the project record from outside.
    final class ProjectBox: @unchecked Sendable {
        var project: ProjectRecord
        init(project: ProjectRecord) { self.project = project }
    }

    @Test func stage2FailurePreservesCacheAndShowsRetry() async throws {
        let project = Self.makeProject()
        let gatherCalls = CallCounter()
        let selectCalls = CallCounter()

        let deps = SearchStageDependencies(
            loadProject:        { _ in project },
            effectiveUsername:  { _ in nil },
            gatherCandidates:   { _, _, _ in gatherCalls.increment(); return [Self.makeBundle()] },
            selectQuotes:       { _, _, _ in
                selectCalls.increment()
                throw ProviderError.rateLimited(retryAfter: nil)
            },
            persistRun:         { _, _ in },
            loadSearchHistory:  { _ in SearchHistoryRecord(current: nil, past: []) }
        )
        let testContainer = try await Self.makeTestContainer()
        let vm = SearchStageViewModel(projectID: project.id, container: testContainer, dependencies: deps)

        await vm.runSearch()

        #expect(gatherCalls.count == 1)
        #expect(selectCalls.count == 1)
        #expect(vm.pendingFetch != nil)
        #expect(vm.lastLLMError != nil)
        #expect(vm.canRetryLLMStage == true)
        #expect(vm.errorText?.contains("Rate limited") == true)
    }

    @Test func retryLLMStageReusesCacheAndDoesNotReHitReddit() async throws {
        let project = Self.makeProject()
        let gatherCalls = CallCounter()
        let selectCalls = CallCounter()
        let persistCalls = CallCounter()
        let llmShouldThrow = CallCounter()
        llmShouldThrow.count = 1

        let deps = SearchStageDependencies(
            loadProject:        { _ in project },
            effectiveUsername:  { _ in nil },
            gatherCandidates:   { _, _, _ in gatherCalls.increment(); return [Self.makeBundle()] },
            selectQuotes:       { _, _, _ in
                selectCalls.increment()
                if llmShouldThrow.count > 0 {
                    llmShouldThrow.count -= 1
                    throw ProviderError.rateLimited(retryAfter: nil)
                }
                return []
            },
            persistRun:         { _, _ in persistCalls.increment() },
            loadSearchHistory:  { _ in SearchHistoryRecord(current: nil, past: []) }
        )
        let testContainer = try await Self.makeTestContainer()
        let vm = SearchStageViewModel(projectID: project.id, container: testContainer, dependencies: deps)

        await vm.runSearch()
        #expect(gatherCalls.count == 1)
        #expect(selectCalls.count == 1)
        #expect(vm.pendingFetch != nil)

        await vm.retryLLMStage()

        #expect(gatherCalls.count == 1)     // stage 1 NOT re-run
        #expect(selectCalls.count == 2)     // LLM hit a second time
        #expect(vm.pendingFetch == nil)     // cache cleared on success
        #expect(vm.lastLLMError == nil)
        #expect(persistCalls.count == 1)
    }

    @Test func fingerprintMismatchOnRetryClearsCacheWithoutCallingLLM() async throws {
        var project = Self.makeProject(topicsApprovedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let selectCalls = CallCounter()
        let projectBox = ProjectBox(project: project)

        let deps = SearchStageDependencies(
            loadProject:        { _ in projectBox.project },
            effectiveUsername:  { _ in nil },
            gatherCandidates:   { _, _, _ in [Self.makeBundle()] },
            selectQuotes:       { _, _, _ in
                selectCalls.increment()
                throw ProviderError.rateLimited(retryAfter: nil)
            },
            persistRun:         { _, _ in },
            loadSearchHistory:  { _ in SearchHistoryRecord(current: nil, past: []) }
        )
        let testContainer = try await Self.makeTestContainer()
        let vm = SearchStageViewModel(projectID: project.id, container: testContainer, dependencies: deps)

        await vm.runSearch()
        #expect(vm.pendingFetch != nil)

        // Simulate the user editing & re-approving Topics between attempts.
        project.topicsApprovedAt = Date(timeIntervalSince1970: 1_700_999_999)
        projectBox.project = project

        let selectCallsBefore = selectCalls.count
        await vm.retryLLMStage()

        #expect(selectCalls.count == selectCallsBefore)         // LLM not called
        #expect(vm.pendingFetch == nil)                          // cache cleared
        #expect(vm.errorText?.contains("changed since the last fetch") == true)
    }

    @Test func stage1FailureLeavesCacheNilAndShowsError() async throws {
        let project = Self.makeProject()
        let deps = SearchStageDependencies(
            loadProject:        { _ in project },
            effectiveUsername:  { _ in nil },
            gatherCandidates:   { _, _, _ in throw RedditAPIError.rateLimited },
            selectQuotes:       { _, _, _ in [] },
            persistRun:         { _, _ in },
            loadSearchHistory:  { _ in SearchHistoryRecord(current: nil, past: []) }
        )
        let testContainer = try await Self.makeTestContainer()
        let vm = SearchStageViewModel(projectID: project.id, container: testContainer, dependencies: deps)

        await vm.runSearch()

        #expect(vm.pendingFetch == nil)
        #expect(vm.lastLLMError == nil)
        #expect(vm.canRetryLLMStage == false)
        #expect(vm.errorText?.contains("rate-limited") == true)
    }

    @Test func strictnessChangeIsNotAFingerprintMismatch() async throws {
        var project = Self.makeProject(strictness: .balanced)
        let selectCalls = CallCounter()
        let projectBox = ProjectBox(project: project)

        let deps = SearchStageDependencies(
            loadProject:        { _ in projectBox.project },
            effectiveUsername:  { _ in nil },
            gatherCandidates:   { _, _, _ in [Self.makeBundle()] },
            selectQuotes:       { _, _, _ in
                selectCalls.increment()
                if selectCalls.count == 1 {
                    throw ProviderError.rateLimited(retryAfter: nil)
                }
                return []
            },
            persistRun:         { _, _ in },
            loadSearchHistory:  { _ in SearchHistoryRecord(current: nil, past: []) }
        )
        let testContainer = try await Self.makeTestContainer()
        let vm = SearchStageViewModel(projectID: project.id, container: testContainer, dependencies: deps)

        await vm.runSearch()
        #expect(vm.pendingFetch != nil)
        #expect(selectCalls.count == 1)

        // Change strictness; fingerprint should NOT flag this.
        project.quoteSelectionStrictness = QuoteSelectionStrictness.strict.rawValue
        projectBox.project = project

        await vm.retryLLMStage()

        #expect(selectCalls.count == 2)      // LLM was retried
        #expect(vm.pendingFetch == nil)       // success path cleared the cache
        #expect(vm.errorText == nil)
    }

    // MARK: - makeRunRecord platform propagation

    @Test func makeRunRecordCarriesHackerNewsPlatform() {
        // Arrange: a bundle whose post is tagged .hackerNews
        let hnPost = Post(
            id: "12345",
            platform: .hackerNews,
            sourceLabel: "ask_hn",
            title: "Ask HN: anything",
            author: "user1",
            selftext: "body text",
            permalink: "https://news.ycombinator.com/item?id=12345",
            score: 42,
            numComments: 7,
            createdUTC: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let quote = SelectedQuote(
            kind: .post,
            itemID: "12345",
            author: "user1",
            body: "body text",
            permalink: "https://news.ycombinator.com/item?id=12345",
            score: 42,
            rationale: "genuine",
            matchedTopic: "test topic"
        )
        let bundle = ExtractionBundle(post: hnPost, matchedTopic: "test topic", comments: [])

        // Act
        let run = SearchStageViewModel.makeRunRecord(bundles: [bundle], selectedQuotes: [quote])

        // Assert: the persisted result carries .hackerNews, not .reddit
        #expect(run.results.count == 1)
        #expect(run.results.first?.platform == .hackerNews)
    }

    /// Builds an AppContainer using the lightest path available — the new
    /// stage flow doesn't touch it (dependencies closures supply everything),
    /// but the view model's init requires it.
    ///
    /// `AppContainer.init()` is already test-safe: it skips the Keychain read
    /// when `XCTestConfigurationFilePath` is set, and creates a temporary local
    /// SwiftData store (acceptable for tests). No credentials are prompted.
    static func makeTestContainer() async throws -> AppContainer {
        AppContainer()
    }
}
