import Foundation
import SwiftData

enum ModelSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            Project.self,
            Material.self,
            ProblemDefinition.self,
            SolutionDefinition.self,
            TopicList.self,
            SearchTopic.self,
            SearchRun.self,
            SearchResult.self,
            SelectedQuoteEntity.self,
            Conversation.self,
            ChatMessage.self,
            ProviderConfig.self
        ]
    }
}

enum ModelMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [ModelSchemaV1.self, ModelSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: ModelSchemaV1.self, toVersion: ModelSchemaV2.self)]
    }
}
