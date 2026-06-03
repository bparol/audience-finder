import Testing
import Foundation
@testable import AudienceFinder

@Suite("ConversationServiceTopics")
struct ConversationServiceTopicsTests {

    actor FakeLLM: LLMProvider {
        let id: LLMProviderID = .claude
        let cannedJSON: String
        private(set) var capturedMessages: [LLMMessage] = []
        private(set) var capturedOptions: LLMOptions?

        init(cannedJSON: String) { self.cannedJSON = cannedJSON }

        func chat(_ messages: [LLMMessage], options: LLMOptions) async throws -> LLMResponse {
            capturedMessages = messages
            capturedOptions = options
            return LLMResponse(content: cannedJSON, stopReason: "end_turn")
        }
    }

    private func makeFixture() async throws -> (LocalRepository, ProjectRecord, LLMProviderRegistry, PromptLibrary) {
        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        let repo = LocalRepository(container: container)
        let project = try await repo.createProject(name: "Cheatah", description: "test")
        try await repo.attachMaterial(projectID: project.id, name: "audience.md",
                                       sourcePath: nil, sourceDirectory: nil,
                                       content: "people want to moderate", contentType: .markdown,
                                       byteSize: 24)
        try await repo.saveProblemDraft(projectID: project.id,
            draft: ProblemDraft(what: "w", who: "x", manifests: "y", alternatives: "z"))
        try await repo.approveProblem(projectID: project.id, at: Date(timeIntervalSince1970: 1_700_000_000))
        try await repo.saveSolutionDraft(projectID: project.id,
            draft: SolutionDraft(what: "a", howItSolves: "b", differentiation: "c"))
        try await repo.approveSolution(projectID: project.id, at: Date(timeIntervalSince1970: 1_700_001_000))

        let registry = LLMProviderRegistry()
        let prompts = PromptLibrary(bundle: AudienceFinderResources.bundle)
        let reloaded = try await repo.loadProject(id: project.id)!
        return (repo, reloaded, registry, prompts)
    }

    @Test func initialTopicsDraftPersistsAndIsReturned() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        let fakeJSON = """
        {"assistantMessage":"Drafted.","updatedDraft":{"phrases":[{"phrase":"alpha","rationale":"first"},{"phrase":"beta","rationale":"second"}]},"proposedToApprove":false}
        """
        let llm = FakeLLM(cannedJSON: fakeJSON)
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        let result = try await service.initializeTopicsStage(projectID: project.id)

        #expect(result.draft.phrases.map(\.phrase) == ["alpha", "beta"])
        #expect(result.draft.phrases[1].rationale == "second")
        #expect(result.assistantMessage == "Drafted.")

        let reloaded = try await repo.loadProject(id: project.id)!
        #expect(reloaded.topics?.draft.phrases.map(\.phrase) == ["alpha", "beta"])

        let turns = try await repo.loadConversation(projectID: project.id, stage: .topics)
        #expect(turns.count == 1)
        #expect(turns[0].role == .assistant)
        #expect(turns[0].content == "Drafted.")
    }

    @Test func initialContextIncludesApprovedProblemAndSolution() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        let fakeJSON = """
        {"assistantMessage":"OK","updatedDraft":{"phrases":[]},"proposedToApprove":false}
        """
        let llm = FakeLLM(cannedJSON: fakeJSON)
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        _ = try await service.initializeTopicsStage(projectID: project.id)

        let captured = await llm.capturedMessages
        let combined = captured.map(\.content).joined(separator: "\n")
        #expect(combined.contains("Approved Problem"))
        #expect(combined.contains("Approved Solution"))
    }

    @Test func refineTopicsAppendsToConversationAndUpdatesDraft() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        try await repo.saveTopics(projectID: project.id,
            draft: TopicsDraft(phrases: [TopicPhrase(phrase: "old", rationale: "old")]))
        try await repo.appendChatMessage(projectID: project.id, stage: .topics,
                                          role: .assistant, content: "starter",
                                          producedDraftSnapshot: nil)

        let fakeJSON = """
        {"assistantMessage":"Updated.","updatedDraft":{"phrases":[{"phrase":"new1","rationale":"r1"},{"phrase":"new2","rationale":"r2"}]},"proposedToApprove":false}
        """
        let llm = FakeLLM(cannedJSON: fakeJSON)
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        let result = try await service.refineTopics(projectID: project.id,
                                                     userMessage: "more concrete phrases")

        #expect(result.draft.phrases.map(\.phrase) == ["new1", "new2"])

        let captured = await llm.capturedMessages
        let userTexts = captured.filter { $0.role == .user }.map(\.content)
        #expect(userTexts.contains(where: { $0.contains("more concrete phrases") }))
    }

    @Test func approveTopicsForwardsToRepository() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        try await repo.saveTopics(projectID: project.id,
            draft: TopicsDraft(phrases: [TopicPhrase(phrase: "x", rationale: "r")]))
        let llm = FakeLLM(cannedJSON: "{}")
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        try await service.approveTopics(projectID: project.id)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.topicsApprovedAt != nil)
        #expect(reloaded?.stage == .search)
    }

    @Test func unapproveTopicsForwardsToRepository() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        try await repo.saveTopics(projectID: project.id,
            draft: TopicsDraft(phrases: [TopicPhrase(phrase: "x", rationale: "r")]))
        try await repo.approveTopics(projectID: project.id, at: Date())
        let llm = FakeLLM(cannedJSON: "{}")
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        try await service.unapproveTopics(projectID: project.id)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.topicsApprovedAt == nil)
        #expect(reloaded?.stage == .topics)
    }
}
