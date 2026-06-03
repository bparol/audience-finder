import Foundation

actor ProjectService {
    private let repository: Repository
    private let ingest: MaterialIngestService

    init(repository: Repository, ingest: MaterialIngestService) {
        self.repository = repository
        self.ingest = ingest
    }

    func listProjects() async throws -> [ProjectRecord] {
        try await repository.listProjects()
    }

    func loadProject(id: UUID) async throws -> ProjectRecord? {
        try await repository.loadProject(id: id)
    }

    /// One-shot project creation that:
    /// 1. creates the Project row
    /// 2. ingests every material directory provided
    /// 3. returns the resulting record snapshot
    func createProject(name: String,
                        description: String?,
                        materialDirectories: [URL]) async throws -> ProjectRecord {
        let project = try await repository.createProject(name: name, description: description)
        for dir in materialDirectories {
            try await ingest.ingest(directory: dir, projectID: project.id)
        }
        guard let reloaded = try await repository.loadProject(id: project.id) else {
            throw RepositoryError.projectNotFound(project.id)
        }
        return reloaded
    }

    func renameProject(id: UUID, newName: String) async throws {
        try await repository.updateProjectName(id: id, name: newName)
    }

    func setQuoteSelectionStrictness(projectID: UUID,
                                      strictness: QuoteSelectionStrictness) async throws {
        try await repository.updateQuoteSelectionStrictness(
            projectID: projectID,
            value: strictness.rawValue
        )
    }

    func deleteProject(id: UUID) async throws {
        try await repository.deleteProject(id: id)
    }
}
