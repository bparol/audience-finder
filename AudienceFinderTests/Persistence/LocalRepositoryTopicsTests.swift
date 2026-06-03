import Testing
import Foundation
import SwiftData
@testable import AudienceFinder

@Suite("LocalRepositoryTopics")
struct LocalRepositoryTopicsTests {
    private func makeRepoAndSolutionApprovedProject() async throws -> (LocalRepository, ProjectRecord) {
        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        let repo = LocalRepository(container: container)
        let project = try await repo.createProject(name: "P", description: nil)
        try await repo.saveProblemDraft(projectID: project.id, draft: ProblemDraft(what: "w", who: "x", manifests: "y", alternatives: "z"))
        try await repo.approveProblem(projectID: project.id, at: Date(timeIntervalSince1970: 1_700_000_000))
        try await repo.saveSolutionDraft(projectID: project.id, draft: SolutionDraft(what: "a", howItSolves: "b", differentiation: "c"))
        try await repo.approveSolution(projectID: project.id, at: Date(timeIntervalSince1970: 1_700_001_000))
        let reloaded = try await repo.loadProject(id: project.id)!
        return (repo, reloaded)
    }

    @Test func saveTopicsPersistsPhrasesInOrder() async throws {
        let (repo, project) = try await makeRepoAndSolutionApprovedProject()
        let draft = TopicsDraft(phrases: [
            TopicPhrase(phrase: "alpha", rationale: "first"),
            TopicPhrase(phrase: "beta", rationale: "second"),
            TopicPhrase(phrase: "gamma", rationale: "third")
        ])
        try await repo.saveTopics(projectID: project.id, draft: draft)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.topics?.draft.phrases.map(\.phrase) == ["alpha", "beta", "gamma"])
        #expect(reloaded?.topics?.draft.phrases[2].rationale == "third")
        #expect(reloaded?.topics?.approvedAt == nil)
    }

    @Test func approveTopicsAdvancesStageToSearch() async throws {
        let (repo, project) = try await makeRepoAndSolutionApprovedProject()
        try await repo.saveTopics(projectID: project.id, draft: TopicsDraft(phrases: [
            TopicPhrase(phrase: "x", rationale: "r")
        ]))

        let when = Date(timeIntervalSince1970: 1_700_002_000)
        try await repo.approveTopics(projectID: project.id, at: when)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.topics?.approvedAt == when)
        #expect(reloaded?.topicsApprovedAt == when)
        #expect(reloaded?.stage == .search)
    }

    @Test func unapproveTopicsWalksStageBackToTopics() async throws {
        let (repo, project) = try await makeRepoAndSolutionApprovedProject()
        try await repo.saveTopics(projectID: project.id, draft: TopicsDraft(phrases: [
            TopicPhrase(phrase: "x", rationale: "r")
        ]))
        try await repo.approveTopics(projectID: project.id, at: Date())

        try await repo.unapproveTopics(projectID: project.id)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.topics?.approvedAt == nil)
        #expect(reloaded?.topicsApprovedAt == nil)
        #expect(reloaded?.stage == .topics)
    }
}
