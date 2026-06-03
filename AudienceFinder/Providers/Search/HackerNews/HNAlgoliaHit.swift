import Foundation

/// One result from Algolia's HN index. Algolia returns a single shape that
/// covers stories, comments, and polls; absent fields decode as nil/empty.
struct HNAlgoliaHit: Decodable, Sendable, Equatable {
    let objectID: String
    let title: String?
    let url: String?
    let author: String?
    let points: Int?
    let numComments: Int?
    let storyText: String?
    let commentText: String?
    let storyID: Int?
    let storyTitle: String?
    let parentID: Int?
    let createdAtI: Int
    let tags: [String]

    enum CodingKeys: String, CodingKey {
        case objectID, title, url, author, points
        case numComments  = "num_comments"
        case storyText    = "story_text"
        case commentText  = "comment_text"
        case storyID      = "story_id"
        case storyTitle   = "story_title"
        case parentID     = "parent_id"
        case createdAtI   = "created_at_i"
        case tags         = "_tags"
    }
}

/// Algolia search-response envelope.
struct HNAlgoliaSearchResponse: Decodable, Sendable {
    let hits: [HNAlgoliaHit]
}
