import Foundation

/// Builds an absolute URL string from a per-platform permalink. For Reddit,
/// permalinks may be path-relative (`/r/foo/comments/abc/`) or already absolute;
/// for Hacker News, they are always absolute (`https://news.ycombinator.com/...`).
enum PermalinkURL {
    /// Returns an absolute URL string for the given permalink, or nil if the
    /// input is empty.
    static func absolute(platform: SearchPlatform, permalink: String?) -> String? {
        guard let permalink, !permalink.isEmpty else { return nil }
        if permalink.hasPrefix("http://") || permalink.hasPrefix("https://") {
            return permalink
        }
        switch platform {
        case .reddit:
            // Reddit `/r/foo/comments/abc/` joined with the canonical host.
            let path = permalink.hasPrefix("/") ? permalink : "/\(permalink)"
            return "https://www.reddit.com\(path)"
        case .hackerNews:
            // HN permalinks should already be absolute. Return as-is for
            // robustness; if it's a bare HN id, build the item URL.
            if let id = Int(permalink) {
                return HNItemPermalinkParser.url(id: String(id))
            }
            return permalink
        }
    }
}
