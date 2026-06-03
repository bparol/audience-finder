import Foundation
import SwiftData

enum PersistenceContainer {
    enum Mode {
        case local                          // Plan 1 default — local SQLite, no CloudKit
        case cloudKit(containerIdentifier: String)
        case inMemory                       // tests
    }

    static func makeContainer(mode: Mode = .local) throws -> ModelContainer {
        let schema = Schema(versionedSchema: ModelSchemaV2.self)
        let configuration: ModelConfiguration

        switch mode {
        case .local:
            configuration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )
        case .cloudKit(let containerId):
            configuration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .private(containerId)
            )
        case .inMemory:
            configuration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
        }

        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// Creates a container that performs a lightweight migration from v1 → v2.
    /// Used by Task 2.2's migration tests against a fixture v1 SQLite store.
    static func makeContainerWithMigration(url: URL) throws -> ModelContainer {
        let schema = Schema(versionedSchema: ModelSchemaV2.self)
        let configuration = ModelConfiguration(
            schema: schema,
            url: url,
            cloudKitDatabase: .none
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: ModelMigrationPlan.self,
            configurations: [configuration]
        )
    }
}
