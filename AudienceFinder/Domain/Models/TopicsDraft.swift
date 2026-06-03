import Foundation

/// Value-type analogue of the persisted `TopicList` entity. The Topics stage's
/// "draft" is just an ordered list of `TopicPhrase` rows.
struct TopicsDraft: Codable, Equatable, Sendable {
    var phrases: [TopicPhrase]

    static let empty = TopicsDraft(phrases: [])

    var isEmpty: Bool { phrases.isEmpty }
}
