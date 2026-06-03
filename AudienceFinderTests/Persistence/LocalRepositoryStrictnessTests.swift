import Testing
import Foundation
import SwiftData
@testable import AudienceFinder

@Suite("LocalRepository — quoteSelectionStrictness")
struct LocalRepositoryStrictnessTests {

    private func makeRepo() throws -> LocalRepository {
        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        return LocalRepository(container: container)
    }

    @Test func freshlyCreatedProjectDefaultsToBalanced() async throws {
        let repo = try makeRepo()
        let created = try await repo.createProject(name: "P1", description: nil)
        let loaded = try await repo.loadProject(id: created.id)
        #expect(loaded?.quoteSelectionStrictness == QuoteSelectionStrictness.balanced.rawValue)
    }

    @Test func updateSetsValueAndReadBackReflectsIt() async throws {
        let repo = try makeRepo()
        let created = try await repo.createProject(name: "P1", description: nil)

        try await repo.updateQuoteSelectionStrictness(
            projectID: created.id,
            value: QuoteSelectionStrictness.strict.rawValue
        )
        let strict = try await repo.loadProject(id: created.id)
        #expect(strict?.quoteSelectionStrictness == "strict")

        try await repo.updateQuoteSelectionStrictness(
            projectID: created.id,
            value: QuoteSelectionStrictness.loose.rawValue
        )
        let loose = try await repo.loadProject(id: created.id)
        #expect(loose?.quoteSelectionStrictness == "loose")
    }

    @Test func updateBumpsUpdatedAt() async throws {
        let repo = try makeRepo()
        let created = try await repo.createProject(name: "P1", description: nil)
        let before = created.updatedAt

        // Sleep a tick so the date comparison is meaningful.
        try await Task.sleep(nanoseconds: 10_000_000)

        try await repo.updateQuoteSelectionStrictness(
            projectID: created.id,
            value: "strict"
        )
        let after = try await repo.loadProject(id: created.id)
        #expect((after?.updatedAt ?? before) > before)
    }

    @Test func updateUnknownProjectThrows() async throws {
        let repo = try makeRepo()
        await #expect(throws: RepositoryError.self) {
            try await repo.updateQuoteSelectionStrictness(
                projectID: UUID(),
                value: "strict"
            )
        }
    }
}
