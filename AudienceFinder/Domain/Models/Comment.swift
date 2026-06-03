import Foundation

/// Platform-neutral comment. Used as a candidate for QuoteSelection and as
/// the value type in the user-replies cache. Reddit base36 ids; HN integer
/// ids rendered as strings.
struct Comment: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let platform: SearchPlatform
    let author: String?
    let body: String
    let score: Int
    let createdUTC: Date
    let permalink: String?
    /// Id of the direct parent (post or comment). Reddit's raw `t1_/t3_`
    /// prefix is stripped before construction so this is directly
    /// comparable to `Post.id` and other `Comment.id` values within the
    /// same platform.
    let parentID: String?
    /// Id of the root post/story of the surrounding thread. Reddit
    /// `link_id` (prefix stripped) or HN `story_id`.
    let threadID: String?
}
