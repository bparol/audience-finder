import Foundation

/// Pulls a list of post titles out of a Reddit `/search.json` response body
/// for display in the See Details modal's per-Discovery Summary section.
/// Tolerant of any malformed input — non-JSON, unexpected shape, or empty
/// listings all return `[]`.
enum DiscoverySummary {
    struct Item: Identifiable, Sendable, Equatable {
        let id: String           // Reddit post id, e.g. "abc123"; falls back to title hash when absent
        let title: String
        let subreddit: String?
        let score: Int?
    }

    static func parse(_ body: String) -> [Item] {
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataDict = root["data"] as? [String: Any],
              let children = dataDict["children"] as? [[String: Any]]
        else { return [] }

        return children.compactMap { child -> Item? in
            guard let postData = child["data"] as? [String: Any],
                  let title = postData["title"] as? String
            else { return nil }
            let id = (postData["id"] as? String) ?? "title-\(title.hashValue)"
            return Item(
                id: id,
                title: title,
                subreddit: postData["subreddit"] as? String,
                score: postData["score"] as? Int
            )
        }
    }
}
