import Foundation

/// Full-thread snapshot loaded via "Load thread context" — all comments in the
/// thread regardless of author. We don't carry user-authored comments here;
/// those live in the canonical `userCommentsByID` cache on the view model,
/// keyed by id, so any update path keeps them current.
struct RedditThreadContext: Codable, Sendable, Equatable {
    let postID: String
    let fetchedAt: Date
    let allComments: [Comment]
}
