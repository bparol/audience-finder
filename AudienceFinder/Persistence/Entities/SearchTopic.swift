import Foundation
import SwiftData

@Model
final class SearchTopic {
    @Attribute(.unique) var id: UUID = UUID()
    var phrase: String = ""
    var rationale: String = ""
    var isCustom: Bool = false
    var orderIndex: Int = 0

    var topicList: TopicList?

    init(phrase: TopicPhrase, orderIndex: Int) {
        self.id = phrase.id
        self.phrase = phrase.phrase
        self.rationale = phrase.rationale
        self.isCustom = phrase.isCustom
        self.orderIndex = orderIndex
    }
}
