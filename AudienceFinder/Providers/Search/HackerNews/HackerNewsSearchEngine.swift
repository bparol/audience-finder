import Foundation

/// Search engine backed by HN's free Algolia index. Two queries per topic
/// phrase (one over `tags=story`, one over `tags=comment`), in parallel,
/// merged and deduped by objectID. Caps at maxPosts to keep token budget
/// downstream consistent with the Reddit engine.
actor HackerNewsSearchEngine: SearchEngine {
    private let client: HNAlgoliaClient
    private let maxPosts: Int

    /// Hits per Algolia call. With two tag-flavored calls per phrase we ask
    /// for 6 each so a single phrase brings ≤ 12 candidates before
    /// cross-phrase dedupe.
    private let hitsPerCall: Int = 6

    init(client: HNAlgoliaClient, maxPosts: Int = 12) {
        self.client = client
        self.maxPosts = maxPosts
    }

    func gatherCandidates(topics: [TopicPhrase],
                          project: ProjectRecord,
                          timeWindow: String) async throws -> [ExtractionBundle] {
        let numericFilters = Self.numericFilters(for: timeWindow)
        var bundles: [ExtractionBundle] = []
        var seen: Set<String> = []

        for topic in topics {
            if bundles.count >= maxPosts {
                AppLog.services.info("HNSearch: hit maxPosts=\(self.maxPosts, privacy: .public) — skipping remaining phrases")
                break
            }
            do {
                async let stories  = client.search(query: topic.phrase, tag: .story,   hitsPerPage: hitsPerCall, numericFilters: numericFilters)
                async let comments = client.search(query: topic.phrase, tag: .comment, hitsPerPage: hitsPerCall, numericFilters: numericFilters)
                let merged = try await stories + comments

                for hit in merged {
                    if bundles.count >= maxPosts { break }
                    if seen.contains(hit.objectID) { continue }
                    guard let post = Self.makePost(from: hit) else { continue }
                    bundles.append(ExtractionBundle(post: post, matchedTopic: topic.phrase, comments: []))
                    seen.insert(hit.objectID)
                }
            } catch {
                AppLog.services.error("HNSearch: phrase '\(topic.phrase, privacy: .public)' failed: \(error.localizedDescription, privacy: .public)")
                continue
            }
        }
        AppLog.services.info("HNSearch: TOTAL \(bundles.count, privacy: .public) bundle(s) across \(topics.count, privacy: .public) topic(s)")
        return bundles
    }

    /// Pick the most specific source label from Algolia's tags array.
    /// Priority: ask_hn > show_hn > poll > comment > story.
    static func sourceLabel(from tags: [String]) -> String {
        if tags.contains(HNTag.askHN.rawValue)   { return HNTag.askHN.rawValue }
        if tags.contains(HNTag.showHN.rawValue)  { return HNTag.showHN.rawValue }
        if tags.contains(HNTag.poll.rawValue)    { return HNTag.poll.rawValue }
        if tags.contains(HNTag.comment.rawValue) { return HNTag.comment.rawValue }
        return HNTag.story.rawValue
    }

    static func makePost(from hit: HNAlgoliaHit) -> Post? {
        let label = sourceLabel(from: hit.tags)
        let isComment = (label == HNTag.comment.rawValue)
        let createdAt = Date(timeIntervalSince1970: TimeInterval(hit.createdAtI))
        let permalink = HNItemPermalinkParser.url(id: hit.objectID)

        if isComment {
            return Post(
                id: hit.objectID,
                platform: .hackerNews,
                sourceLabel: label,
                title: "(HN comment in '\(hit.storyTitle ?? "thread")')",
                author: hit.author,
                selftext: hit.commentText ?? "",
                permalink: permalink,
                score: hit.points ?? 0,
                numComments: 0,
                createdUTC: createdAt
            )
        } else {
            return Post(
                id: hit.objectID,
                platform: .hackerNews,
                sourceLabel: label,
                title: hit.title ?? "(no title)",
                author: hit.author,
                selftext: hit.storyText ?? hit.url ?? "",
                permalink: permalink,
                score: hit.points ?? 0,
                numComments: hit.numComments ?? 0,
                createdUTC: createdAt
            )
        }
    }

    /// Map our TimeRange rawValues to Algolia `numericFilters` strings.
    static func numericFilters(for timeWindow: String) -> String? {
        let now = Int(Date().timeIntervalSince1970)
        let secondsAgo: Int?
        switch timeWindow {
        case "day":   secondsAgo = 86_400
        case "week":  secondsAgo = 7 * 86_400
        case "month": secondsAgo = 30 * 86_400
        case "year":  secondsAgo = 365 * 86_400
        default:      secondsAgo = nil
        }
        guard let s = secondsAgo else { return nil }
        return "created_at_i>\(now - s)"
    }
}
