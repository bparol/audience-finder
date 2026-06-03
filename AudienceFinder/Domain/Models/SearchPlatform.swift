import Foundation

/// Which social platform a Search run is targeting. Added one-at-a-time as
/// the corresponding adapter (Discovery + Extraction) lands.
enum SearchPlatform: String, CaseIterable, Codable, Sendable, Identifiable {
    case reddit
    case hackerNews = "hacker_news"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reddit:     return "Reddit"
        case .hackerNews: return "Hacker News"
        }
    }

    var systemImage: String {
        switch self {
        case .reddit:     return "bubble.left.and.bubble.right"
        case .hackerNews: return "newspaper"
        }
    }

    /// Short hostname label for help text ("reddit.com", "news.ycombinator.com").
    var hostLabel: String {
        switch self {
        case .reddit:     return "reddit.com"
        case .hackerNews: return "news.ycombinator.com"
        }
    }
}
