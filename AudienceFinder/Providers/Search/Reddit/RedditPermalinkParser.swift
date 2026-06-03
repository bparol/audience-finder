import Foundation

/// Pulls (subreddit, postID, optional commentID) out of a Reddit permalink.
/// Handles both post URLs and comment URLs.
///
/// Post:    https://www.reddit.com/r/loseit/comments/abc123/some_slug/
/// Comment: https://www.reddit.com/r/loseit/comments/abc123/some_slug/xyz789/
enum RedditPermalinkParser {
    struct Parsed: Sendable, Equatable {
        let subreddit: String
        let postID: String
        let commentID: String?
    }

    static func parse(_ permalink: String) -> Parsed? {
        // Accept full URLs or path-only forms.
        let path: String
        if let url = URL(string: permalink), let p = url.path.nonEmpty {
            path = p
        } else if permalink.hasPrefix("/") {
            path = permalink
        } else {
            return nil
        }
        // Expect /r/<sub>/comments/<postID>/<slug>[/<commentID>][/]
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 4,
              parts[0] == "r",
              parts[2] == "comments"
        else { return nil }
        let subreddit = parts[1]
        let postID = parts[3]
        let commentID = parts.count >= 6 ? parts[5] : nil
        return Parsed(subreddit: subreddit, postID: postID, commentID: commentID)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
