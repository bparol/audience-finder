import Foundation

/// Platform-neutral candidate post. Carries enough Reddit-flavoured fields
/// (sourceLabel, score, numComments) that the Reddit pipeline can populate
/// it directly; Hacker News and future platforms fill the same shape with
/// their own values.
struct Post: Codable, Equatable, Sendable, Identifiable {
    /// Platform-native item identifier. Reddit base36 ("abc123"); HN integer
    /// rendered as a string ("12345678").
    let id: String
    /// Which platform this post was sourced from.
    let platform: SearchPlatform
    /// Subcommunity / section / tag the item belongs to. Reddit subreddit
    /// without the "r/" prefix ("loseit"); HN Algolia tag ("ask_hn",
    /// "show_hn", "story", "comment").
    let sourceLabel: String
    let title: String
    let author: String?
    let selftext: String
    let permalink: String
    let score: Int
    let numComments: Int
    let createdUTC: Date

    /// Convenience URL built from `permalink` via `PermalinkURL.absolute`.
    /// For Reddit posts the path is rooted at reddit.com; for HN items the
    /// permalink is already absolute.
    var url: URL? {
        PermalinkURL.absolute(platform: platform, permalink: permalink).flatMap(URL.init(string:))
    }
}
