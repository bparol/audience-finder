import Foundation

/// One candidate post produced by Discovery, tagged with the topic phrase that surfaced it.
struct DiscoveryHit: Sendable, Equatable {
    let post: Post
    let matchedTopic: String
}

/// Runs each approved topic phrase through `RedditAPIClient` and produces a deduplicated
/// candidate list. Sequential per-phrase (Reddit doesn't love a burst of parallel hits).
actor DiscoveryService {
    private let client: RedditAPIClient

    init(client: RedditAPIClient) {
        self.client = client
    }

    func discover(topics: [TopicPhrase],
                  postsPerPhrase: Int = 3,
                  maxPosts: Int = 12,
                  maxAgeDays: Int = 180,
                  timeWindow: String = "year") async throws -> [DiscoveryHit] {
        var seen = Set<String>()
        var out: [DiscoveryHit] = []
        let cutoff = Date(timeIntervalSinceNow: -TimeInterval(maxAgeDays * 86_400))

        for topic in topics {
            if out.count >= maxPosts {
                AppLog.services.info("Discovery: hit maxPosts=\(maxPosts, privacy: .public) — skipping remaining phrases")
                break
            }
            do {
                AppLog.services.info("Discovery: searching '\(topic.phrase, privacy: .public)' (site-wide, t=\(timeWindow, privacy: .public), cutoff \(maxAgeDays, privacy: .public)d, limit=\(postsPerPhrase, privacy: .public))")
                let posts = try await client.searchPosts(
                    query: topic.phrase,
                    subreddit: nil,
                    limit: postsPerPhrase,
                    timeWindow: timeWindow,
                    recordingPhrase: topic.phrase
                )
                var kept = 0, droppedDupe = 0, droppedAge = 0
                for p in posts {
                    if seen.contains(p.id) {
                        droppedDupe += 1
                        AppLog.services.info("Discovery: DROP dupe '\(p.id, privacy: .public)' r/\(p.sourceLabel, privacy: .public) — already surfaced by an earlier phrase")
                        continue
                    }
                    if p.createdUTC < cutoff {
                        droppedAge += 1
                        AppLog.services.info("Discovery: DROP age '\(p.id, privacy: .public)' r/\(p.sourceLabel, privacy: .public) created=\(p.createdUTC.description, privacy: .public)")
                        continue
                    }
                    seen.insert(p.id)
                    out.append(DiscoveryHit(post: p, matchedTopic: topic.phrase))
                    kept += 1
                    AppLog.services.info("Discovery: KEEP '\(p.id, privacy: .public)' r/\(p.sourceLabel, privacy: .public) score=\(p.score, privacy: .public) num_comments=\(p.numComments, privacy: .public) title=\"\(p.title.prefix(80), privacy: .public)\"")
                    if out.count >= maxPosts { break }
                }
                AppLog.services.info("Discovery: phrase '\(topic.phrase, privacy: .public)' → \(posts.count, privacy: .public) raw / kept=\(kept, privacy: .public) dupe=\(droppedDupe, privacy: .public) age=\(droppedAge, privacy: .public)")
            } catch RedditAPIError.rateLimited {
                // Rate-limit is a global signal, not phrase-specific. Re-throw so
                // the UI surfaces the actual 429 instead of an empty-results state.
                AppLog.services.error("Discovery: phrase '\(topic.phrase, privacy: .public)' hit Reddit rate limit — aborting search")
                throw RedditAPIError.rateLimited
            } catch {
                // Per-phrase failure shouldn't kill the whole search — log and continue.
                AppLog.services.error("Discovery: phrase '\(topic.phrase, privacy: .public)' failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        AppLog.services.info("Discovery: TOTAL \(out.count, privacy: .public) hit(s) across \(topics.count, privacy: .public) topic(s)")
        return out
    }
}
