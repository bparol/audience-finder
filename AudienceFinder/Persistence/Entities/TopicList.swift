import Foundation
import SwiftData

@Model
final class TopicList {
    @Attribute(.unique) var id: UUID = UUID()
    var approvedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \SearchTopic.topicList) var phrases: [SearchTopic] = []
    var project: Project?

    init() {
        self.id = UUID()
    }

    /// Snapshot the persisted phrases into a value-type draft, sorted by `orderIndex`.
    var draft: TopicsDraft {
        let sorted = phrases.sorted(by: { $0.orderIndex < $1.orderIndex })
        return TopicsDraft(phrases: sorted.map { row in
            TopicPhrase(
                id: row.id,
                phrase: row.phrase,
                rationale: row.rationale,
                isCustom: row.isCustom
            )
        })
    }
}
