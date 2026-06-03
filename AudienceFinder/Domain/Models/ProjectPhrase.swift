import Foundation

/// A user-added phrase scoped to a single project. Platform-agnostic by
/// design — these don't belong to Reddit, HN, or any specific social network.
/// What the user does with them comes later (search-augmentation, tagging,
/// reminder phrases — TBD).
struct ProjectPhrase: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    var text: String
    let createdAt: Date

    init(id: UUID = UUID(), text: String, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
}
