import Testing
import Foundation
import SwiftData
@testable import AudienceFinder

@Suite("LocalRepositorySolution")
struct LocalRepositorySolutionTests {
    private func makeRepoAndApprovedProject() async throws -> (LocalRepository, ProjectRecord) {
        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        let repo = LocalRepository(container: container)
        let project = try await repo.createProject(name: "P", description: nil)
        try await repo.saveProblemDraft(projectID: project.id, draft: ProblemDraft(what: "w", who: "x", manifests: "y", alternatives: "z"))
        try await repo.approveProblem(projectID: project.id, at: Date(timeIntervalSince1970: 1_700_000_000))
        let reloaded = try await repo.loadProject(id: project.id)!
        return (repo, reloaded)
    }

    @Test func saveSolutionDraftPersists() async throws {
        let (repo, project) = try await makeRepoAndApprovedProject()
        let draft = SolutionDraft(what: "what", howItSolves: "how", differentiation: "why")
        try await repo.saveSolutionDraft(projectID: project.id, draft: draft)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.solution?.draft == draft)
        #expect(reloaded?.solution?.approvedAt == nil)
    }

    @Test func approveSolutionAdvancesStageToTopics() async throws {
        let (repo, project) = try await makeRepoAndApprovedProject()
        try await repo.saveSolutionDraft(projectID: project.id, draft: .empty)

        let when = Date(timeIntervalSince1970: 1_700_001_000)
        try await repo.approveSolution(projectID: project.id, at: when)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.solution?.approvedAt == when)
        #expect(reloaded?.solutionApprovedAt == when)
        #expect(reloaded?.stage == .topics)
    }

    @Test func unapproveSolutionWalksStageBackToSolution() async throws {
        let (repo, project) = try await makeRepoAndApprovedProject()
        try await repo.saveSolutionDraft(projectID: project.id, draft: .empty)
        try await repo.approveSolution(projectID: project.id, at: Date())

        try await repo.unapproveSolution(projectID: project.id)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.solution?.approvedAt == nil)
        #expect(reloaded?.solutionApprovedAt == nil)
        #expect(reloaded?.stage == .solution)
    }
}
