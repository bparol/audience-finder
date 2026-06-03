import Foundation

/// Algolia-side tags supported by the HN search index. We only emit `story`
/// and `comment` for query construction in V1; the other cases are present
/// so the response parser (`HNAlgoliaHit.tags`) can be matched against them
/// in source-label selection (see `HackerNewsSearchEngine.sourceLabel(from:)`).
enum HNTag: String, Sendable {
    case story
    case comment
    case askHN  = "ask_hn"
    case showHN = "show_hn"
    case poll
}
