import Foundation

/// Builds and parses Hacker News item permalinks of the form
/// `https://news.ycombinator.com/item?id=<id>`.
enum HNItemPermalinkParser {
    static func url(id: String) -> String {
        "https://news.ycombinator.com/item?id=\(id)"
    }

    static func parseItemID(_ raw: String) -> String? {
        guard let components = URLComponents(string: raw),
              components.host == "news.ycombinator.com",
              components.path == "/item" else {
            return nil
        }
        guard let id = components.queryItems?.first(where: { $0.name == "id" })?.value,
              !id.isEmpty else {
            return nil
        }
        return id
    }
}
