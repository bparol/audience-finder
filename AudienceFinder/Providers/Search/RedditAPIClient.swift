import Foundation

/// URLSession-backed client for Reddit's public JSON endpoints. No auth, no API key —
/// we just send a custom `User-Agent` and ask for JSON. Rate-limited; the caller is
/// expected to keep concurrency modest (see `ExtractionService`).
actor RedditAPIClient {
    /// Fallback User-Agent used when no Reddit handle is configured. Once
    /// the user has typed their handle in Settings, every request uses
    /// `Self.specUserAgent(for:)` instead — Reddit's API guidelines call
    /// out the `<platform>:<app-id>:<version> (by /u/<user>)` shape, and
    /// some CDN tiers select content based on whether the UA matches it.
    static let userAgent = "AudienceFinder/0.1 (macOS)"

    /// Reddit-spec-compliant User-Agent. The `by /u/<user>` suffix is the
    /// piece their docs request; we include it when the user has configured
    /// a handle in Settings.
    static func specUserAgent(for handle: String?) -> String {
        guard let h = handle?.trimmingCharacters(in: .whitespacesAndNewlines), !h.isEmpty else {
            return userAgent
        }
        let cleaned: String
        if h.lowercased().hasPrefix("/u/") { cleaned = String(h.dropFirst(3)) }
        else if h.lowercased().hasPrefix("u/") { cleaned = String(h.dropFirst(2)) }
        else { cleaned = h }
        return "macos:com.boguslawparol.audiencefinder:0.1 (by /u/\(cleaned))"
    }

    private let session: URLSession
    private let decoder: JSONDecoder
    /// Optional wire recorder. When non-nil, every HTTP call (success or
    /// failure) is recorded for the "See Details" modal. Default nil means no
    /// capture overhead in production paths that don't need it.
    private let recorder: WireRecorder?
    /// User's Reddit handle (from Settings). When present, every request
    /// goes out with the Reddit-spec User-Agent format that names the user,
    /// which seems to put us on a less-aggressively-cached CDN tier.
    private let handle: String?
    /// Optional closure that returns the current `Cookie:` header string
    /// (e.g. `"reddit_session=abc; token_v2=xyz"`). Invoked synchronously
    /// on each outbound request. `nil` closure = unauthenticated (legacy)
    /// behaviour; closure returning `nil` or empty string also = no header.
    private let cookieProvider: (@Sendable () -> String?)?

    /// Minimum gap between outbound requests. Reddit's anti-bot scoring is
    /// sticky for hours once it fires (we hit a sustained 403 lockout earlier
    /// in this branch). 3.0s ≈ 20 req/min — well under the historical
    /// ~60 req/min unauthenticated ceiling, slow enough that a normal search
    /// (≤17 calls) still completes in under a minute given the LLM step
    /// dominates total time anyway. Bias toward "safer" — getting locked out
    /// for hours costs more than 50 seconds of throttle.
    private let minGapSeconds: TimeInterval = 3.0
    private var lastRequestAt: Date = .distantPast

    init(session: URLSession = .shared,
         recorder: WireRecorder? = nil,
         handle: String? = nil,
         cookieProvider: (@Sendable () -> String?)? = nil) {
        self.session = session
        self.decoder = Self.makeDecoder()
        self.recorder = recorder
        self.handle = handle
        self.cookieProvider = cookieProvider
    }

    func searchPosts(query: String,
                      subreddit: String?,
                      limit: Int = 25,
                      timeWindow: String = "year",
                      recordingPhrase: String? = nil) async throws -> [Post] {
        guard let url = Self.searchURL(query: query,
                                        subreddit: subreddit,
                                        limit: limit,
                                        timeWindow: timeWindow) else {
            throw RedditAPIError.badURL
        }
        AppLog.providers.info("Reddit.searchPosts → GET \(url.absoluteString, privacy: .public)")
        let kind: HTTPWireCapture.Kind? = recordingPhrase.map { .discovery(phrase: $0) }
        let data = try await get(url, recordingKind: kind)
        let posts = try Self.decodePostListing(data: data, decoder: decoder)
        AppLog.providers.info("Reddit.searchPosts ← \(data.count, privacy: .public) bytes / \(posts.count, privacy: .public) posts (query=\"\(query, privacy: .public)\")")
        return posts
    }

    func fetchComments(postID: String,
                       subreddit: String,
                       limit: Int = 25,
                       recordExtraction: Bool = false) async throws -> [Comment] {
        guard let url = Self.commentsURL(subreddit: subreddit, postID: postID, limit: limit) else {
            throw RedditAPIError.badURL
        }
        AppLog.providers.info("Reddit.fetchComments → GET \(url.absoluteString, privacy: .public)")
        let kind: HTTPWireCapture.Kind? = recordExtraction
            ? .extraction(postID: postID, sourceLabel: subreddit)
            : nil
        let data = try await get(url, recordingKind: kind)
        let comments = try Self.decodeCommentListing(data: data, decoder: decoder)
        AppLog.providers.info("Reddit.fetchComments ← \(data.count, privacy: .public) bytes / \(comments.count, privacy: .public) comments (post=\(postID, privacy: .public))")
        return comments
    }

    /// Fetch a user's most recent comments (one page, up to ~100). Each returned
    /// `Comment` already carries `threadID` (parent post) and `parentID`.
    func fetchUserComments(username: String, limit: Int = 100) async throws -> [Comment] {
        guard let url = Self.userCommentsURL(username: username, limit: limit) else {
            throw RedditAPIError.badURL
        }
        AppLog.providers.info("Reddit.fetchUserComments → GET \(url.absoluteString, privacy: .public)")
        let data = try await get(url, recordingKind: nil)
        let comments = try Self.decodeUserCommentsListing(data: data, decoder: decoder)
        AppLog.providers.info("Reddit.fetchUserComments ← \(data.count, privacy: .public) bytes / \(comments.count, privacy: .public) comments (user=\(username, privacy: .public))")
        return comments
    }

    /// Fetch the FULL comment tree for a thread — no top-N cap. Used for the
    /// "Load thread context" button so we can spot user replies buried deep in
    /// the conversation, not just the top 12 we usually pull for filtering.
    func fetchFullThread(postID: String, subreddit: String) async throws -> [Comment] {
        guard let url = Self.fullThreadURL(subreddit: subreddit, postID: postID) else {
            throw RedditAPIError.badURL
        }
        let data = try await get(url, recordingKind: nil)
        return try Self.decodeFullThread(data: data, decoder: decoder)
    }

    // MARK: - URL composition (static for unit testing)

    static func searchURL(query: String,
                           subreddit: String?,
                           limit: Int,
                           timeWindow: String = "year") -> URL? {
        // Strip Lucene-reserved chars + collapse whitespace per the Reddit
        // query construction spec. Topic phrases generated by the LLM are
        // supposed to obey the same rules, but the sanitizer is a belt-and-
        // braces guard for stray punctuation the model emitted by accident
        // or for hand-edited phrases.
        let q = RedditQuerySanitizer.sanitize(query)
        var components: URLComponents?
        if let subreddit, !subreddit.isEmpty {
            let cleaned = subreddit.hasPrefix("r/") ? String(subreddit.dropFirst(2)) : subreddit
            components = URLComponents(string: "https://www.reddit.com/r/\(cleaned)/search.json")
            components?.queryItems = [
                URLQueryItem(name: "q", value: q),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "restrict_sr", value: "on"),
                URLQueryItem(name: "sort", value: "relevance"),
                URLQueryItem(name: "t", value: timeWindow)
            ]
        } else {
            components = URLComponents(string: "https://www.reddit.com/search.json")
            components?.queryItems = [
                URLQueryItem(name: "q", value: q),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "type", value: "link"),
                URLQueryItem(name: "sort", value: "relevance"),
                URLQueryItem(name: "t", value: timeWindow)
            ]
        }
        return components?.url
    }

    static func commentsURL(subreddit: String, postID: String, limit: Int) -> URL? {
        let cleaned = subreddit.hasPrefix("r/") ? String(subreddit.dropFirst(2)) : subreddit
        var components = URLComponents(string: "https://www.reddit.com/r/\(cleaned)/comments/\(postID).json")
        components?.queryItems = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "depth", value: "1"),
            URLQueryItem(name: "sort", value: "top")
        ]
        return components?.url
    }

    static func userCommentsURL(username: String, limit: Int) -> URL? {
        let cleaned = username.hasPrefix("u/") ? String(username.dropFirst(2)) : username
        var components = URLComponents(string: "https://www.reddit.com/user/\(cleaned)/comments.json")
        components?.queryItems = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "sort", value: "new")
        ]
        return components?.url
    }

    static func fullThreadURL(subreddit: String, postID: String) -> URL? {
        let cleaned = subreddit.hasPrefix("r/") ? String(subreddit.dropFirst(2)) : subreddit
        var components = URLComponents(string: "https://www.reddit.com/r/\(cleaned)/comments/\(postID).json")
        let cacheBuster = String(Int(Date().timeIntervalSince1970 * 1000))
        components?.queryItems = [
            URLQueryItem(name: "sort", value: "top"),
            URLQueryItem(name: "_t", value: cacheBuster)
        ]
        return components?.url
    }

    // MARK: - Decoding (static for unit testing)

    static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let secs = try container.decode(Double.self)
            return Date(timeIntervalSince1970: secs)
        }
        return d
    }

    static func decodePostListing(data: Data, decoder: JSONDecoder) throws -> [Post] {
        do {
            let listing = try decoder.decode(RedditListing<RedditPostData>.self, from: data)
            return listing.data.children.compactMap { child in
                guard child.kind == "t3" else { return nil }
                let d = child.data
                return Post(
                    id: d.id,
                    platform: .reddit,
                    sourceLabel: d.subreddit,
                    title: d.title,
                    author: d.author,
                    selftext: d.selftext ?? "",
                    permalink: d.permalink,
                    score: d.score,
                    numComments: d.numComments,
                    createdUTC: d.createdUTC
                )
            }
        } catch {
            throw RedditAPIError.decoding(detail: error.localizedDescription)
        }
    }

    static func decodeCommentListing(data: Data, decoder: JSONDecoder) throws -> [Comment] {
        // Reddit's comments endpoint returns TWO listings in an array: [postListing, commentListing].
        do {
            let listings = try decoder.decode([RedditListing<RedditAnything>].self, from: data)
            guard listings.count >= 2 else { return [] }
            return listings[1].data.children.compactMap { Self.commentFromChild($0) }
        } catch {
            throw RedditAPIError.decoding(detail: error.localizedDescription)
        }
    }

    /// Decode the user-comments listing. Each child is a t1 with `link_id`
    /// (parent post) and `parent_id` (immediate parent) — both already
    /// captured on the resulting `Comment` via `commentFromChild`.
    static func decodeUserCommentsListing(data: Data, decoder: JSONDecoder) throws -> [Comment] {
        do {
            let listing = try decoder.decode(RedditListing<RedditAnything>.self, from: data)
            return listing.data.children.compactMap { commentFromChild($0) }
        } catch {
            throw RedditAPIError.decoding(detail: error.localizedDescription)
        }
    }

    /// Recursively flattens the comment tree of a full-thread response.
    /// Returns every t1 comment present (top-level + all nested replies).
    static func decodeFullThread(data: Data, decoder: JSONDecoder) throws -> [Comment] {
        do {
            let listings = try decoder.decode([RedditListing<RedditAnything>].self, from: data)
            guard listings.count >= 2 else { return [] }
            var out: [Comment] = []
            for child in listings[1].data.children {
                walkComments(child: child, into: &out)
            }
            return out
        } catch {
            throw RedditAPIError.decoding(detail: error.localizedDescription)
        }
    }

    private static func walkComments(child: RedditChild<RedditAnything>, into out: inout [Comment]) {
        if child.kind == "t1", let c = commentFromChild(child) {
            out.append(c)
        }
        // Nested `replies` is itself a Listing (or empty string / 0 when no replies).
        if let replies = child.data.repliesListing {
            for r in replies.data.children {
                walkComments(child: r, into: &out)
            }
        }
    }

    private static func commentFromChild(_ child: RedditChild<RedditAnything>) -> Comment? {
        guard child.kind == "t1", let body = child.data.body else { return nil }
        return Comment(
            id: child.data.id ?? UUID().uuidString,
            platform: .reddit,
            author: child.data.author,
            body: body,
            score: child.data.score ?? 0,
            createdUTC: child.data.createdUTC ?? Date(timeIntervalSince1970: 0),
            permalink: child.data.permalink,
            parentID: child.data.parentID.map(stripRedditPrefix),
            threadID: child.data.linkID.map(stripRedditPrefix)
        )
    }

    /// Strips Reddit's typed prefix (`t1_`, `t3_`, etc.) leaving the bare id.
    private static func stripRedditPrefix(_ raw: String) -> String {
        if raw.count > 3 && raw.contains("_") {
            return String(raw.split(separator: "_", maxSplits: 1).last ?? Substring(raw))
        }
        return raw
    }

    // MARK: - Networking

    /// Internal: HTTP GET with optional rate-limit retry and optional wire
    /// capture. `recordingKind` is supplied by the caller because this layer
    /// doesn't know whether the URL is a discovery or extraction call.
    private func get(_ url: URL,
                     recordingKind: HTTPWireCapture.Kind?,
                     retriesRemaining: Int = 1) async throws -> Data {
        let elapsed = Date().timeIntervalSince(lastRequestAt)
        if elapsed < minGapSeconds {
            let sleepFor = minGapSeconds - elapsed
            try? await Task.sleep(nanoseconds: UInt64(sleepFor * 1_000_000_000))
        }
        lastRequestAt = Date()

        var request = URLRequest(url: url)
        // Defeat URLSession's local cache.
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue(Self.specUserAgent(for: handle), forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Standard browser-ish hints. Reddit's CDN tier selection appears
        // to look at Accept-Language and Accept-Encoding presence.
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("gzip, deflate, br", forHTTPHeaderField: "Accept-Encoding")
        // Ask every upstream cache to revalidate. Reddit's CDN sometimes
        // honours these client directives (Varnish does when configured to
        // pass them); cheap to send regardless.
        request.setValue("no-cache, no-store, must-revalidate", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        // Session cookies — injected when the user has signed in via the
        // WKWebView flow. With cookies Reddit serves the authenticated view
        // (includes just-posted comments, personalised feed, etc.).
        if let cookieHeader = cookieProvider?(), !cookieHeader.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let started = Date()
        do {
            let (data, response) = try await session.data(for: request)
            let took = Date().timeIntervalSince(started)
            guard let http = response as? HTTPURLResponse else {
                if let kind = recordingKind {
                    await recorder?.recordHTTP(.init(
                        id: UUID(),
                        platform: .reddit,
                        kind: kind,
                        url: url,
                        method: "GET",
                        statusCode: nil,
                        responseBody: "",
                        errorDescription: "non-HTTP response",
                        timestamp: started,
                        elapsed: took
                    ))
                }
                throw RedditAPIError.networkFailure(detail: "non-HTTP response")
            }

            let body = String(data: data, encoding: .utf8) ?? "(non-UTF8 \(data.count) bytes)"
            if let kind = recordingKind {
                await recorder?.recordHTTP(.init(
                    id: UUID(),
                    platform: .reddit,
                    kind: kind,
                    url: url,
                    method: "GET",
                    statusCode: http.statusCode,
                    responseBody: body,
                    errorDescription: nil,
                    timestamp: started,
                    elapsed: took
                ))
            }

            switch http.statusCode {
            case 200..<300: return data
            case 429:
                if retriesRemaining > 0 {
                    AppLog.providers.info("Reddit: 429 — backing off 4s then retrying \(url.absoluteString, privacy: .public)")
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    return try await get(url, recordingKind: recordingKind, retriesRemaining: retriesRemaining - 1)
                }
                throw RedditAPIError.rateLimited
            default:
                throw RedditAPIError.http(status: http.statusCode, body: body)
            }
        } catch let err where !(err is RedditAPIError) {
            // Pre-response failure (DNS, connection drop, etc.). Capture the
            // attempt and rethrow.
            let took = Date().timeIntervalSince(started)
            if let kind = recordingKind {
                await recorder?.recordHTTP(.init(
                    id: UUID(),
                    platform: .reddit,
                    kind: kind,
                    url: url,
                    method: "GET",
                    statusCode: nil,
                    responseBody: "",
                    errorDescription: err.localizedDescription,
                    timestamp: started,
                    elapsed: took
                ))
            }
            throw err
        }
    }
}

// MARK: - Wire types (private to this file)

private struct RedditListing<Child: Decodable & Sendable>: Decodable, Sendable {
    let data: ListingData<Child>

    struct ListingData<C: Decodable & Sendable>: Decodable, Sendable {
        let children: [RedditChild<C>]
    }
}

private struct RedditChild<C: Decodable & Sendable>: Decodable, Sendable {
    let kind: String
    let data: C
}

private struct RedditPostData: Decodable, Sendable {
    let id: String
    let subreddit: String
    let title: String
    let author: String?
    let selftext: String?
    let permalink: String
    let score: Int
    let numComments: Int
    let createdUTC: Date

    enum CodingKeys: String, CodingKey {
        case id, subreddit, title, author, selftext, permalink, score
        case numComments = "num_comments"
        case createdUTC = "created_utc"
    }
}

/// Permissive decoder for the comments endpoint, since the first listing carries posts
/// and the second carries comments; the same shape decodes both into one Sendable bag.
/// Also carries `linkID` (for user-comments listing) and a nested `repliesListing`
/// (for the full-thread tree walker).
fileprivate struct RedditAnything: Decodable, Sendable {
    let id: String?
    let author: String?
    let body: String?
    let score: Int?
    let createdUTC: Date?
    let permalink: String?
    let linkID: String?
    let parentID: String?
    let repliesListing: RedditListing<RedditAnything>?

    enum CodingKeys: String, CodingKey {
        case id, author, body, score, permalink, replies
        case createdUTC = "created_utc"
        case linkID     = "link_id"
        case parentID   = "parent_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id        = try c.decodeIfPresent(String.self, forKey: .id)
        self.author    = try c.decodeIfPresent(String.self, forKey: .author)
        self.body      = try c.decodeIfPresent(String.self, forKey: .body)
        self.score     = try c.decodeIfPresent(Int.self, forKey: .score)
        self.permalink = try c.decodeIfPresent(String.self, forKey: .permalink)
        self.linkID    = try c.decodeIfPresent(String.self, forKey: .linkID)
        self.parentID  = try c.decodeIfPresent(String.self, forKey: .parentID)
        if let secs = try c.decodeIfPresent(Double.self, forKey: .createdUTC) {
            self.createdUTC = Date(timeIntervalSince1970: secs)
        } else {
            self.createdUTC = nil
        }
        // `replies` is either a Listing object OR an empty string "" when there
        // are no replies. Try the object first, swallow the empty-string case.
        self.repliesListing = try? c.decode(RedditListing<RedditAnything>.self, forKey: .replies)
    }
}
