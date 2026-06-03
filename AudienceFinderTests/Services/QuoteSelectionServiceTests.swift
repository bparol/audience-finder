import Testing
import Foundation
@testable import AudienceFinder

@Suite("QuoteSelectionService")
struct QuoteSelectionServiceTests {

    actor FakeLLM: LLMProvider {
        let id: LLMProviderID = .claude
        let cannedJSON: String
        private(set) var capturedMessages: [LLMMessage] = []
        private(set) var capturedSystemPrompt: String?

        init(cannedJSON: String) { self.cannedJSON = cannedJSON }

        func chat(_ messages: [LLMMessage], options: LLMOptions) async throws -> LLMResponse {
            capturedMessages = messages
            capturedSystemPrompt = options.systemPrompt
            return LLMResponse(content: cannedJSON, stopReason: "end_turn")
        }
    }

    private func makeFixture() async throws -> (LocalRepository, ProjectRecord, LLMProviderRegistry, PromptLibrary, [ExtractionBundle]) {
        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        let repo = LocalRepository(container: container)
        let project = try await repo.createProject(name: "Cheatah", description: "test")
        try await repo.saveProblemDraft(projectID: project.id,
            draft: ProblemDraft(what: "w", who: "x", manifests: "y", alternatives: "z"))
        try await repo.approveProblem(projectID: project.id, at: Date(timeIntervalSince1970: 1_700_000_000))
        try await repo.saveSolutionDraft(projectID: project.id,
            draft: SolutionDraft(what: "a", howItSolves: "b", differentiation: "c"))
        try await repo.approveSolution(projectID: project.id, at: Date(timeIntervalSince1970: 1_700_001_000))

        let registry = LLMProviderRegistry()
        let prompts = PromptLibrary(bundle: AudienceFinderResources.bundle)
        let reloaded = try await repo.loadProject(id: project.id)!

        let post = Post(id: "abc123", platform: .reddit, sourceLabel: "loseit",
                               title: "Trying to moderate", author: "userA",
                               selftext: "I keep slipping after a few days",
                               permalink: "/r/loseit/comments/abc123/",
                               score: 42, numComments: 7,
                               createdUTC: Date(timeIntervalSince1970: 1_700_000_000))
        let c1 = Comment(id: "c1", platform: .reddit, author: "userB",
                          body: "I want to cut down, not quit completely.",
                          score: 15, createdUTC: Date(timeIntervalSince1970: 1_700_000_100),
                          permalink: "/r/loseit/comments/abc123/c1/",
                          parentID: "abc123", threadID: "abc123")
        let c2 = Comment(id: "c2", platform: .reddit, author: "userC",
                          body: "Lol just stop drinking",
                          score: 1, createdUTC: Date(timeIntervalSince1970: 1_700_000_200),
                          permalink: "/r/loseit/comments/abc123/c2/",
                          parentID: "abc123", threadID: "abc123")
        let bundle = ExtractionBundle(post: post,
                                       matchedTopic: "moderate alcohol",
                                       comments: [c1, c2])
        return (repo, reloaded, registry, prompts, [bundle])
    }

    @Test func selectsKEEPRowsAndDropsOthers() async throws {
        let (_, project, registry, prompts, bundles) = try await makeFixture()
        // Claude keeps the post + c1; drops c2.
        let cannedJSON = """
        {"selected":[
          {"redditID":"abc123","kind":"post","rationale":"specific personal frustration","matchedTopic":"moderate alcohol"},
          {"redditID":"c1","kind":"comment","rationale":"names the goal in their own words","matchedTopic":"moderate alcohol"}
        ]}
        """
        let llm = FakeLLM(cannedJSON: cannedJSON)
        await registry.register(llm)
        let svc = QuoteSelectionService(llmRegistry: registry, prompts: prompts)

        let quotes = try await svc.select(bundles: bundles, project: project)
        #expect(quotes.count == 2)
        #expect(quotes[0].kind == .post)
        #expect(quotes[0].itemID == "abc123")
        #expect(quotes[0].body.contains("slipping"))
        #expect(quotes[1].kind == .comment)
        #expect(quotes[1].itemID == "c1")
        #expect(quotes[1].body.contains("cut down"))
        #expect(quotes[1].permalink == "/r/loseit/comments/abc123/c1/")
    }

    @Test func emptySelectedArrayReturnsZero() async throws {
        let (_, project, registry, prompts, bundles) = try await makeFixture()
        let llm = FakeLLM(cannedJSON: #"{"selected":[]}"#)
        await registry.register(llm)
        let svc = QuoteSelectionService(llmRegistry: registry, prompts: prompts)

        let quotes = try await svc.select(bundles: bundles, project: project)
        #expect(quotes.isEmpty)
    }

    @Test func malformedJSONThrows() async throws {
        let (_, project, registry, prompts, bundles) = try await makeFixture()
        let llm = FakeLLM(cannedJSON: "not json")
        await registry.register(llm)
        let svc = QuoteSelectionService(llmRegistry: registry, prompts: prompts)

        await #expect(throws: ProviderError.self) {
            _ = try await svc.select(bundles: bundles, project: project)
        }
    }

    @Test func unknownRedditIDsAreDropped() async throws {
        let (_, project, registry, prompts, bundles) = try await makeFixture()
        let cannedJSON = """
        {"selected":[
          {"redditID":"abc123","kind":"post","rationale":"good","matchedTopic":null},
          {"redditID":"hallucinated_id","kind":"comment","rationale":"made up","matchedTopic":null}
        ]}
        """
        let llm = FakeLLM(cannedJSON: cannedJSON)
        await registry.register(llm)
        let svc = QuoteSelectionService(llmRegistry: registry, prompts: prompts)

        let quotes = try await svc.select(bundles: bundles, project: project)
        #expect(quotes.count == 1)
        #expect(quotes[0].itemID == "abc123")
    }

    @Test func balancedStrictnessLoadsBalancedPrompt() async throws {
        let (_, projectBase, registry, prompts, bundles) = try await makeFixture()
        var project = projectBase
        project.quoteSelectionStrictness = QuoteSelectionStrictness.balanced.rawValue
        let llm = FakeLLM(cannedJSON: #"{"selected":[]}"#)
        await registry.register(llm)
        let svc = QuoteSelectionService(llmRegistry: registry, prompts: prompts)

        _ = try await svc.select(bundles: bundles, project: project)
        let prompt = await llm.capturedSystemPrompt ?? ""
        #expect(prompt.contains("When in doubt: KEEP"))
        #expect(!prompt.contains("STRICT"))
        #expect(!prompt.contains("LOOSE"))
    }

    @Test func looseStrictnessLoadsLoosePrompt() async throws {
        let (_, projectBase, registry, prompts, bundles) = try await makeFixture()
        var project = projectBase
        project.quoteSelectionStrictness = QuoteSelectionStrictness.loose.rawValue
        let llm = FakeLLM(cannedJSON: #"{"selected":[]}"#)
        await registry.register(llm)
        let svc = QuoteSelectionService(llmRegistry: registry, prompts: prompts)

        _ = try await svc.select(bundles: bundles, project: project)
        let prompt = await llm.capturedSystemPrompt ?? ""
        #expect(prompt.contains("LOOSE"))
        #expect(prompt.contains("When in any doubt at all: KEEP"))
    }

    @Test func strictStrictnessLoadsStrictPrompt() async throws {
        let (_, projectBase, registry, prompts, bundles) = try await makeFixture()
        var project = projectBase
        project.quoteSelectionStrictness = QuoteSelectionStrictness.strict.rawValue
        let llm = FakeLLM(cannedJSON: #"{"selected":[]}"#)
        await registry.register(llm)
        let svc = QuoteSelectionService(llmRegistry: registry, prompts: prompts)

        _ = try await svc.select(bundles: bundles, project: project)
        let prompt = await llm.capturedSystemPrompt ?? ""
        #expect(prompt.contains("STRICT"))
        #expect(prompt.contains("When in doubt: DROP"))
    }

    @Test func unknownStrictnessFallsBackToBalancedPrompt() async throws {
        let (_, projectBase, registry, prompts, bundles) = try await makeFixture()
        var project = projectBase
        project.quoteSelectionStrictness = "weird-value"
        let llm = FakeLLM(cannedJSON: #"{"selected":[]}"#)
        await registry.register(llm)
        let svc = QuoteSelectionService(llmRegistry: registry, prompts: prompts)

        _ = try await svc.select(bundles: bundles, project: project)
        let prompt = await llm.capturedSystemPrompt ?? ""
        #expect(prompt.contains("When in doubt: KEEP"))
        #expect(!prompt.contains("LOOSE"))
        #expect(!prompt.contains("STRICT"))
    }
}
