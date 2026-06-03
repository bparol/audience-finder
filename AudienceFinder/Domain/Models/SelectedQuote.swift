import Foundation

/// One quote Claude judged to be genuine audience voice. Persisted under a
/// `SearchResult` (one per Reddit thread that had any kept quotes).
struct SelectedQuote: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let kind: Kind
    let itemID: String          // post or comment id (platform-specific, no prefix)
    let author: String?
    let body: String
    let permalink: String?      // platform-specific permalink — may be a path (Reddit) or absolute URL (HN); resolve via PermalinkURL.absolute with the parent result's platform
    let score: Int
    let rationale: String       // Claude's one-line "why this is audience voice"
    let matchedTopic: String?   // the topic phrase that surfaced it
    let createdUTC: Date?       // when the post or comment was made

    enum Kind: String, Codable, Sendable {
        case post
        case comment
    }

    init(id: UUID = UUID(),
         kind: Kind,
         itemID: String,
         author: String?,
         body: String,
         permalink: String?,
         score: Int,
         rationale: String,
         matchedTopic: String?,
         createdUTC: Date? = nil) {
        self.id = id
        self.kind = kind
        self.itemID = itemID
        self.author = author
        self.body = body
        self.permalink = permalink
        self.score = score
        self.rationale = rationale
        self.matchedTopic = matchedTopic
        self.createdUTC = createdUTC
    }
}
