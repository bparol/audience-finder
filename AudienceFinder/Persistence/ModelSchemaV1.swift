import Foundation
import SwiftData

enum ModelSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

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
