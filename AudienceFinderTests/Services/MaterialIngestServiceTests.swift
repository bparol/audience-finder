import Testing
import Foundation
@testable import AudienceFinder

@Suite("MaterialIngestService")
struct MaterialIngestServiceTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("af-ingest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func ingestsSupportedExtensionsOnly() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        try "# Markdown".write(to: dir.appendingPathComponent("a.md"),
                               atomically: true, encoding: .utf8)
        try "plain text".write(to: dir.appendingPathComponent("b.txt"),
                                atomically: true, encoding: .utf8)
        // image file should be ignored
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: dir.appendingPathComponent("c.png"))

        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        let repo = LocalRepository(container: container)
        let project = try await repo.createProject(name: "P", description: nil)

        let service = MaterialIngestService(repository: repo,
                                            supportedExtensions: ["md", "txt"],
                                            maxFileBytes: 1_000_000)
        try await service.ingest(directory: dir, projectID: project.id)

        let reloaded = try await repo.loadProject(id: project.id)!
        let names = Set(reloaded.materials.map(\.name))
        #expect(names == ["a.md", "b.txt"])

        let md = reloaded.materials.first(where: { $0.name == "a.md" })!
        #expect(md.contentType == .markdown)
        let txt = reloaded.materials.first(where: { $0.name == "b.txt" })!
        #expect(txt.contentType == .plainText)
    }

    @Test func skipsFilesOverSizeLimit() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try String(repeating: "x", count: 5_000)
            .write(to: dir.appendingPathComponent("big.md"),
                   atomically: true, encoding: .utf8)

        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        let repo = LocalRepository(container: container)
        let project = try await repo.createProject(name: "P", description: nil)

        let service = MaterialIngestService(repository: repo,
                                            supportedExtensions: ["md"],
                                            maxFileBytes: 100)
        try await service.ingest(directory: dir, projectID: project.id)

        let reloaded = try await repo.loadProject(id: project.id)!
        #expect(reloaded.materials.isEmpty)
    }
}
