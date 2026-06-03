import Testing
import Foundation
@testable import AudienceFinder

@Suite("HackerNewsSearchEngine")
struct HackerNewsSearchEngineTests {

    // MARK: - Helpers

    private func makeProject() -> ProjectRecord {
        ProjectRecord(
            id: UUID(),
            name: "T",
            createdAt: Date(),
            updatedAt: Date(),
            stage: .search,
            inputDescription: nil,
            materials: [],
            problem: nil,
            problemApprovedAt: nil,
            solution: nil,
            solutionApprovedAt: nil,
            topics: nil,
            topicsApprovedAt: nil,
            latestSearch: nil,
            llmProviderId: LLMProviderID.claude.rawValue,
            llmModelId: "claude-sonnet-4-6",
            quoteSelectionStrictness: QuoteSelectionStrictness.balanced.rawValue
        )
    }

    private func makePhrase(_ s: String) -> TopicPhrase {
        TopicPhrase(phrase: s, rationale: "", isCustom: false)
    }

    /// Minimal Algolia JSON response for one story hit.
    private func storyHitsJSON(objectID: String) -> String {
        """
        {"hits":[{"objectID":"\(objectID)","title":"Test Story","author":"user1","points":10,"num_comments":5,"created_at_i":1700000000,"_tags":["story"]}]}
        """
    }

    /// Algolia JSON response with a single comment hit.
    private func commentHitsJSON(objectID: String) -> String {
        """
        {"hits":[{"objectID":"\(objectID)","author":"user2","points":3,"comment_text":"Some comment","story_id":42,"story_title":"Parent","parent_id":42,"created_at_i":1700000000,"_tags":["comment"]}]}
        """
    }

    private func emptyHitsJSON() -> String {
        #"{"hits":[]}"#
    }

    // MARK: - Tests

    @Test func parallelStoryAndCommentQueriesPerPhraseDedupedAcrossTags() async throws {
        // Both story and comment tags return the same objectID — should dedupe to 1 bundle.
        // We count HTTP calls via an actor-safe counter.
        actor Counter { var count = 0; func increment() { count += 1 } }
        let counter = Counter()

        let session = HNTestURLProtocol.makeSession { request in
            Task { await counter.increment() }
            let url = request.url?.absoluteString ?? ""
            if url.contains("tags=story") {
                return (200, #"{"hits":[{"objectID":"100","title":"Dedup Story","author":"u","points":1,"num_comments":0,"created_at_i":1700000000,"_tags":["story"]}]}"#)
            } else {
                return (200, #"{"hits":[{"objectID":"100","author":"u","points":1,"comment_text":"dup","story_id":100,"story_title":"T","parent_id":100,"created_at_i":1700000000,"_tags":["comment"]}]}"#)
            }
        }

        let client = HNAlgoliaClient(session: session)
        let engine = HackerNewsSearchEngine(client: client, maxPosts: 12)
        let bundles = try await engine.gatherCandidates(
            topics: [makePhrase("dedup test")],
            project: makeProject(),
            timeWindow: "all"
        )

        let callCount = await counter.count
        #expect(callCount == 2)
        #expect(bundles.count == 1)
    }

    @Test func crossPhraseDedupe() async throws {
        // Two topic phrases both return objectID "777" — should dedupe to 1 bundle total.
        let session = HNTestURLProtocol.makeSession { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("tags=story") {
                return (200, #"{"hits":[{"objectID":"777","title":"Cross Dedup","author":"u","points":5,"num_comments":2,"created_at_i":1700000000,"_tags":["story"]}]}"#)
            } else {
                return (200, #"{"hits":[]}"#)
            }
        }

        let client = HNAlgoliaClient(session: session)
        let engine = HackerNewsSearchEngine(client: client, maxPosts: 12)
        let bundles = try await engine.gatherCandidates(
            topics: [makePhrase("phrase one"), makePhrase("phrase two")],
            project: makeProject(),
            timeWindow: "all"
        )

        #expect(bundles.count == 1)
    }

    @Test func storyHitMapsCorrectly() async throws {
        let storyJSON = """
        {"hits":[{"objectID":"42","title":"Ask HN","author":"pg","points":99,"num_comments":12,"story_text":"body","created_at_i":1700000000,"_tags":["story","ask_hn"]}]}
        """
        let session = HNTestURLProtocol.makeSession { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("tags=story") {
                return (200, storyJSON)
            } else {
                return (200, #"{"hits":[]}"#)
            }
        }

        let client = HNAlgoliaClient(session: session)
        let engine = HackerNewsSearchEngine(client: client, maxPosts: 12)
        let bundles = try await engine.gatherCandidates(
            topics: [makePhrase("ask hn test")],
            project: makeProject(),
            timeWindow: "all"
        )

        let bundle = try #require(bundles.first)
        let post = bundle.post
        #expect(post.platform == .hackerNews)
        #expect(post.id == "42")
        #expect(post.sourceLabel == "ask_hn")
        #expect(post.title == "Ask HN")
        #expect(post.author == "pg")
        #expect(post.score == 99)
        #expect(post.numComments == 12)
        #expect(post.selftext == "body")
        #expect(post.permalink == "https://news.ycombinator.com/item?id=42")
    }

    @Test func commentHitMapsCorrectly() async throws {
        let commentJSON = """
        {"hits":[{"objectID":"500","author":"a","points":5,"comment_text":"quote body","story_id":42,"story_title":"Parent thread","parent_id":42,"created_at_i":1700000000,"_tags":["comment"]}]}
        """
        let session = HNTestURLProtocol.makeSession { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("tags=comment") {
                return (200, commentJSON)
            } else {
                return (200, #"{"hits":[]}"#)
            }
        }

        let client = HNAlgoliaClient(session: session)
        let engine = HackerNewsSearchEngine(client: client, maxPosts: 12)
        let bundles = try await engine.gatherCandidates(
            topics: [makePhrase("comment test")],
            project: makeProject(),
            timeWindow: "all"
        )

        let bundle = try #require(bundles.first)
        let post = bundle.post
        #expect(post.platform == .hackerNews)
        #expect(post.id == "500")
        #expect(post.sourceLabel == "comment")
        #expect(post.title.contains("Parent thread"))
        #expect(post.selftext == "quote body")
        #expect(post.permalink == "https://news.ycombinator.com/item?id=500")
    }

    @Test func maxPostsCapHonored() async throws {
        // 3 phrases × 2 calls each. Story call returns 8 unique hits per phrase.
        // With cap=12 we should get exactly 12 bundles.
        actor IDGen { var next = 1000; func take() -> Int { let v = next; next += 1; return v } }
        let idGen = IDGen()

        let session = HNTestURLProtocol.makeSession { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("tags=story") {
                // Generate 8 unique hits
                var hitsArray: [String] = []
                for i in 0..<8 {
                    let id = "\(url.hashValue.magnitude % 1_000_000 + UInt(i) * 1000)"
                    hitsArray.append("""
                    {"objectID":"\(id)_\(i)","title":"Story \(i)","author":"u","points":1,"num_comments":0,"created_at_i":1700000000,"_tags":["story"]}
                    """)
                }
                return (200, "{\"hits\":[\(hitsArray.joined(separator: ","))]}")
            } else {
                return (200, #"{"hits":[]}"#)
            }
        }

        let client = HNAlgoliaClient(session: session)
        let engine = HackerNewsSearchEngine(client: client, maxPosts: 12)
        let bundles = try await engine.gatherCandidates(
            topics: [makePhrase("phrase A"), makePhrase("phrase B"), makePhrase("phrase C")],
            project: makeProject(),
            timeWindow: "all"
        )

        #expect(bundles.count == 12)
    }

    @Test func dayTimeWindowSetsNumericFilters() async throws {
        // Capture the URL and verify numericFilters starts with "created_at_i>"
        final class Box<T: Sendable>: @unchecked Sendable { var value: T?; init() {} }
        let captured = Box<URL?>()

        let session = HNTestURLProtocol.makeSession { request in
            // Only capture the first URL (story query)
            if captured.value == nil {
                captured.value = request.url
            }
            return (200, #"{"hits":[]}"#)
        }

        let client = HNAlgoliaClient(session: session)
        let engine = HackerNewsSearchEngine(client: client, maxPosts: 12)
        _ = try await engine.gatherCandidates(
            topics: [makePhrase("day filter test")],
            project: makeProject(),
            timeWindow: "day"
        )

        let url = try #require(captured.value as? URL)
        let comps = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = comps.queryItems ?? []
        func param(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let numericFilters = try #require(param("numericFilters"))
        #expect(numericFilters.hasPrefix("created_at_i>"))
    }

    @Test func sourceLabelPrecedenceAskHNBeforeStory() {
        // "ask_hn" should win over "story" and "front_page" because it is
        // more specific — priority order: ask_hn > show_hn > poll > comment > story.
        let label = HackerNewsSearchEngine.sourceLabel(from: ["story", "ask_hn", "front_page"])
        #expect(label == "ask_hn")
    }
}
