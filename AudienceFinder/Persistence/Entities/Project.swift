import Foundation
import SwiftData

@Model
final class Project {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = "Untitled Project"
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var stageRaw: String = Stage.problem.rawValue

    var inputDescription: String?

    @Relationship(deleteRule: .cascade, inverse: \Material.project) var materials: [Material] = []
    @Relationship(deleteRule: .cascade, inverse: \ProblemDefinition.project) var problem: ProblemDefinition?
    @Relationship(deleteRule: .cascade, inverse: \SolutionDefinition.project) var solution: SolutionDefinition?
    @Relationship(deleteRule: .cascade, inverse: \TopicList.project) var topicList: TopicList?
    /// Every search the user has ever run on this project, oldest-first by
    /// `ranAt`. The Search tab uses the newest entry as "current" and the rest
    /// as the "Past Search Results" section. Cascade so deleting the project
    /// reaps the whole history.
    @Relationship(deleteRule: .cascade, inverse: \SearchRun.project) var searchRuns: [SearchRun] = []
    @Relationship(deleteRule: .cascade, inverse: \Conversation.project) var conversations: [Conversation] = []
    @Relationship(deleteRule: .cascade, inverse: \ProviderConfig.project) var providerConfig: ProviderConfig?

    init(name: String, inputDescription: String? = nil) {
        self.id = UUID()
        self.name = name
        self.createdAt = Date()
        self.updatedAt = Date()
        self.inputDescription = inputDescription
    }

    var stage: Stage {
        get { Stage(rawValue: stageRaw) ?? .problem }
        set { stageRaw = newValue.rawValue }
    }
}
