import Foundation
import SwiftData

@Model
final class Conversation {
    @Attribute(.unique) var id: UUID = UUID()
    var stageRaw: String = Stage.problem.rawValue

    @Relationship(deleteRule: .cascade, inverse: \ChatMessage.conversation) var messages: [ChatMessage] = []

    var project: Project?

    init(stage: Stage) {
        self.id = UUID()
        self.stageRaw = stage.rawValue
    }

    var stage: Stage {
        get { Stage(rawValue: stageRaw) ?? .problem }
        set { stageRaw = newValue.rawValue }
    }
}
