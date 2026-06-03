import Testing
import Foundation
@testable import AudienceFinder

@Suite("ConversationServiceSolution")
struct ConversationServiceSolutionTests {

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

        let registry = LLMProviderRegistry()
        let prompts = PromptLibrary(bundle: AudienceFinderResources.bundle)
        let reloaded = try await repo.loadProject(id: project.id)!
        return (repo, reloaded, registry, prompts)
    }

    @Test func initialSolutionDraftPersistsAndIsReturned() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        let fakeJSON = """
        {"assistantMessage":"Drafted.","updatedDraft":{"what":"a","howItSolves":"b","differentiation":"c"},"proposedToApprove":false}
        """
        let llm = FakeLLM(cannedJSON: fakeJSON)
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        let result = try await service.initializeSolutionStage(projectID: project.id)

        #expect(result.draft == SolutionDraft(what: "a", howItSolves: "b", differentiation: "c"))
        #expect(result.assistantMessage == "Drafted.")

        let reloaded = try await repo.loadProject(id: project.id)!
        #expect(reloaded.solution?.draft == result.draft)

        let turns = try await repo.loadConversation(projectID: project.id, stage: .solution)
        #expect(turns.count == 1)
        #expect(turns[0].role == .assistant)
        #expect(turns[0].content == "Drafted.")
    }

    @Test func initialContextIncludesApprovedProblem() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        let fakeJSON = """
        {"assistantMessage":"OK","updatedDraft":{"what":"","howItSolves":"","differentiation":""},"proposedToApprove":false}
        """
        let llm = FakeLLM(cannedJSON: fakeJSON)
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        _ = try await service.initializeSolutionStage(projectID: project.id)

        let captured = await llm.capturedMessages
        let combined = captured.map(\.content).joined(separator: "\n")
        #expect(combined.contains("Approved Problem"))
        #expect(combined.contains("Who has it") || combined.contains("x"))
    }

    @Test func refineSolutionAppendsToConversationAndUpdatesDraft() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        try await repo.saveSolutionDraft(projectID: project.id,
            draft: SolutionDraft(what: "old", howItSolves: "old", differentiation: "old"))
        try await repo.appendChatMessage(projectID: project.id, stage: .solution,
                                          role: .assistant, content: "starter",
                                          producedDraftSnapshot: nil)

        let fakeJSON = """
        {"assistantMessage":"Updated.","updatedDraft":{"what":"new-a","howItSolves":"new-b","differentiation":"new-c"},"proposedToApprove":false}
        """
        let llm = FakeLLM(cannedJSON: fakeJSON)
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        let result = try await service.refineSolution(projectID: project.id,
                                                       userMessage: "tighten differentiation")

        #expect(result.draft == SolutionDraft(what: "new-a", howItSolves: "new-b", differentiation: "new-c"))

        let captured = await llm.capturedMessages
        let userTexts = captured.filter { $0.role == .user }.map(\.content)
        #expect(userTexts.contains(where: { $0.contains("tighten differentiation") }))
    }

    @Test func approveSolutionForwardsToRepository() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        try await repo.saveSolutionDraft(projectID: project.id, draft: .empty)
        let llm = FakeLLM(cannedJSON: "{}")
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        try await service.approveSolution(projectID: project.id)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.solutionApprovedAt != nil)
        #expect(reloaded?.stage == .topics)
    }

    @Test func unapproveSolutionForwardsToRepository() async throws {
        let (repo, project, registry, prompts) = try await makeFixture()
        try await repo.saveSolutionDraft(projectID: project.id, draft: .empty)
        try await repo.approveSolution(projectID: project.id, at: Date())
        let llm = FakeLLM(cannedJSON: "{}")
        await registry.register(llm)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        try await service.unapproveSolution(projectID: project.id)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.solutionApprovedAt == nil)
        #expect(reloaded?.stage == .solution)
    }
}
