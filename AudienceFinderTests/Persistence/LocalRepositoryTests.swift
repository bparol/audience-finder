import Testing
import Foundation
import SwiftData
@testable import AudienceFinder

@Suite("LocalRepository")
struct LocalRepositoryTests {
    private func makeRepo() throws -> LocalRepository {
        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        return LocalRepository(container: container)
    }

    @Test func createProjectThenLoadReturnsIt() async throws {
        let repo = try makeRepo()
        let created = try await repo.createProject(name: "Cheatah", description: "test desc")

        let loaded = try await repo.loadProject(id: created.id)
        #expect(loaded?.name == "Cheatah")
        #expect(loaded?.inputDescription == "test desc")
        #expect(loaded?.stage == .problem)
        #expect(loaded?.llmProviderId == LLMProviderID.claude.rawValue)
    }

    @Test func listProjectsIncludesCreated() async throws {
        let repo = try makeRepo()
        _ = try await repo.createProject(name: "A", description: nil)
        _ = try await repo.createProject(name: "B", description: nil)
        let all = try await repo.listProjects()
        #expect(all.count == 2)
        #expect(Set(all.map(\.name)) == ["A", "B"])
    }

    @Test func attachMaterialPersistsIt() async throws {
        let repo = try makeRepo()
        let p = try await repo.createProject(name: "P", description: nil)
        try await repo.attachMaterial(
            projectID: p.id,
            name: "audience.md",
            sourcePath: "/Users/me/audience.md",
            sourceDirectory: "/Users/me",
            content: "hello world",
            contentType: .markdown,
            byteSize: 11
        )
        let reloaded = try await repo.loadProject(id: p.id)
        #expect(reloaded?.materials.count == 1)
        #expect(reloaded?.materials.first?.name == "audience.md")
        #expect(reloaded?.materials.first?.content == "hello world")
    }

    @Test func saveProblemDraftPersists() async throws {
        let repo = try makeRepo()
        let p = try await repo.createProject(name: "P", description: nil)
        let draft = ProblemDraft(what: "w", who: "x", manifests: "y", alternatives: "z")
        try await repo.saveProblemDraft(projectID: p.id, draft: draft)

        let reloaded = try await repo.loadProject(id: p.id)
        #expect(reloaded?.problem?.draft == draft)
        #expect(reloaded?.problem?.approvedAt == nil)
    }

    @Test func approveProblemSetsTimestampAndAdvancesStage() async throws {
        let repo = try makeRepo()
        let p = try await repo.createProject(name: "P", description: nil)
        try await repo.saveProblemDraft(projectID: p.id, draft: .empty)

        let when = Date(timeIntervalSince1970: 1_700_000_000)
        try await repo.approveProblem(projectID: p.id, at: when)

        let reloaded = try await repo.loadProject(id: p.id)
        #expect(reloaded?.problem?.approvedAt == when)
        #expect(reloaded?.stage == .solution,
                "approving Problem must advance Project.stage to .solution")
    }

    @Test func appendingChatMessagesPreservesOrder() async throws {
        let repo = try makeRepo()
        let p = try await repo.createProject(name: "P", description: nil)
        try await repo.appendChatMessage(projectID: p.id, stage: .problem, role: .user,
                                          content: "hello", producedDraftSnapshot: nil)
        try await repo.appendChatMessage(projectID: p.id, stage: .problem, role: .assistant,
                                          content: "hi there", producedDraftSnapshot: nil)

        let turns = try await repo.loadConversation(projectID: p.id, stage: .problem)
        #expect(turns.count == 2)
        #expect(turns[0].role == .user)
        #expect(turns[0].content == "hello")
        #expect(turns[1].role == .assistant)
        #expect(turns[1].content == "hi there")
    }

    @Test func deleteProjectCascades() async throws {
        let repo = try makeRepo()
        let p = try await repo.createProject(name: "P", description: nil)
        try await repo.attachMaterial(projectID: p.id, name: "m", sourcePath: nil,
                                       sourceDirectory: nil, content: "x",
                                       contentType: .markdown, byteSize: 1)
        try await repo.deleteProject(id: p.id)

        #expect(try await repo.loadProject(id: p.id) == nil)
        #expect(try await repo.listProjects().isEmpty)
    }
}
