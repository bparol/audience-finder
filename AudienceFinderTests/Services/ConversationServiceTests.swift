import Testing
import Foundation
@testable import AudienceFinder

@Suite("ConversationService")
struct ConversationServiceTests {

    /// Fake LLM that returns a canned `LLMRefinementResponse`-shaped JSON payload.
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

    private func makeRepoAndProject() async throws -> (LocalRepository, ProjectRecord) {
        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        let repo = LocalRepository(container: container)
        let project = try await repo.createProject(name: "Cheatah", description: "test")
        try await repo.attachMaterial(
            projectID: project.id,
            name: "audience.md",
            sourcePath: "/tmp/audience.md",
            sourceDirectory: "/tmp",
            content: "people want to moderate",
            contentType: .markdown,
            byteSize: 24
        )
        return (repo, project)
    }

    @Test func initialDraftPersistsAndIsReturned() async throws {
        let (repo, project) = try await makeRepoAndProject()
        let fakeJSON = """
        {"assistantMessage":"Drafted.","updatedDraft":{"what":"w","who":"x","manifests":"y","alternatives":"z"},"proposedToApprove":false}
        """
        let llm = FakeLLM(cannedJSON: fakeJSON)
        let registry = LLMProviderRegistry()
        await registry.register(llm)
        let prompts = PromptLibrary(bundle: AudienceFinderResources.bundle) // problem.md is in app bundle

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        let result = try await service.initializeProblemStage(projectID: project.id)

        #expect(result.draft == ProblemDraft(what: "w", who: "x", manifests: "y", alternatives: "z"))
        #expect(result.assistantMessage == "Drafted.")
        #expect(result.proposedToApprove == false)

        let reloaded = try await repo.loadProject(id: project.id)!
        #expect(reloaded.problem?.draft == result.draft)

        let turns = try await repo.loadConversation(projectID: project.id, stage: .problem)
        #expect(turns.count == 1, "initial pass records the assistant turn")
        #expect(turns[0].role == .assistant)
        #expect(turns[0].content == "Drafted.")
    }

    @Test func refineSendsHistoryToLLMAndUpdatesDraft() async throws {
        let (repo, project) = try await makeRepoAndProject()
        // Pretend an initial draft already exists
        try await repo.saveProblemDraft(projectID: project.id,
            draft: ProblemDraft(what: "old-w", who: "old-x", manifests: "old-y", alternatives: "old-z"))
        try await repo.appendChatMessage(projectID: project.id, stage: .problem,
            role: .assistant, content: "previous draft", producedDraftSnapshot: nil)

        let fakeJSON = """
        {"assistantMessage":"Updated.","updatedDraft":{"what":"new-w","who":"new-x","manifests":"new-y","alternatives":"new-z"},"proposedToApprove":false}
        """
        let llm = FakeLLM(cannedJSON: fakeJSON)
        let registry = LLMProviderRegistry()
        await registry.register(llm)
        let prompts = PromptLibrary(bundle: AudienceFinderResources.bundle)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        let result = try await service.refineProblem(projectID: project.id, userMessage: "narrow audience")

        #expect(result.draft == ProblemDraft(what: "new-w", who: "new-x", manifests: "new-y", alternatives: "new-z"))
        #expect(result.assistantMessage == "Updated.")

        let captured = await llm.capturedMessages
        let userTexts = captured.filter { $0.role == .user }.map(\.content)
        #expect(userTexts.contains(where: { $0.contains("narrow audience") }))
    }

    @Test func malformedJSONFromLLMThrows() async throws {
        let (repo, project) = try await makeRepoAndProject()
        let llm = FakeLLM(cannedJSON: "not json at all")
        let registry = LLMProviderRegistry()
        await registry.register(llm)
        let prompts = PromptLibrary(bundle: AudienceFinderResources.bundle)

        let service = ConversationService(repository: repo, llmRegistry: registry, prompts: prompts)
        await #expect(throws: ProviderError.self) {
            _ = try await service.initializeProblemStage(projectID: project.id)
        }
    }
}
