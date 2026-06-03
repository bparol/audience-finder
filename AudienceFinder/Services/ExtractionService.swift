import Foundation

/// One post plus its top-level comments (sorted by score, Reddit-side).
struct ExtractionBundle: Sendable {
    let post: Post
    let matchedTopic: String
    let comments: [Comment]
}

/// For each `DiscoveryHit`, fetches the post's top comments. Sequential: the underlying
/// `RedditAPIClient` is an actor that already enforces ~1 req/sec, so parallelism here
/// only complicates control flow without buying anything.
actor ExtractionService {
    private let client: RedditAPIClient

    init(client: RedditAPIClient) {
        self.client = client
    }

    func extract(from hits: [DiscoveryHit],
                 commentsPerPost: Int = 12,
                 maxAgeDays: Int = 180) async throws -> [ExtractionBundle] {
        guard !hits.isEmpty else { return [] }
        let cutoff = Date(timeIntervalSinceNow: -TimeInterval(maxAgeDays * 86_400))
        var out: [ExtractionBundle] = []
        for hit in hits {
            if let bundle = try await Self.fetchOne(hit: hit, limit: commentsPerPost, cutoff: cutoff, client: client) {
                out.append(bundle)
            }
        }
        return out
    }

    private static func fetchOne(hit: DiscoveryHit,
                                  limit: Int,
                                  cutoff: Date,
                                  client: RedditAPIClient) async throws -> ExtractionBundle? {
        do {
            let comments = try await client.fetchComments(
                postID: hit.post.id,
                subreddit: hit.post.sourceLabel,
                limit: limit,
                recordExtraction: true
            )
            let fresh = comments.filter { $0.createdUTC >= cutoff }
            let stale = comments.count - fresh.count
            AppLog.services.info("Extraction: '\(hit.post.id, privacy: .public)' r/\(hit.post.sourceLabel, privacy: .public) raw=\(comments.count, privacy: .public) kept=\(fresh.count, privacy: .public) stale=\(stale, privacy: .public)")
            return ExtractionBundle(post: hit.post,
                                     matchedTopic: hit.matchedTopic,
                                     comments: fresh)
        } catch RedditAPIError.rateLimited {
            // Rate-limit is a global signal — abort extraction so the UI surfaces
            // the 429 instead of returning a partial / empty result set.
            AppLog.services.error("Extraction: '\(hit.post.id, privacy: .public)' hit Reddit rate limit — aborting extraction")
            throw RedditAPIError.rateLimited
        } catch {
            AppLog.services.error("Extraction: '\(hit.post.id, privacy: .public)' failed: \(error.localizedDescription, privacy: .public)")
            // Keep the post even if comments failed — Claude can still judge the title/body.
            return ExtractionBundle(post: hit.post,
                                     matchedTopic: hit.matchedTopic,
                                     comments: [])
        }
    }
}
