import Testing
import Foundation
@testable import AudienceFinder

@Suite("HNAlgoliaClient")
struct HNAlgoliaClientTests {

    // MARK: - URL construction

    @Test func searchURLContainsExpectedQueryParams() async throws {
        // Capture the outbound request URL for inspection.
        final class Box<T: Sendable>: @unchecked Sendable { var value: T?; init() {} }
        let captured = Box<URL>()

        let session = HNTestURLProtocol.makeSession { request in
            captured.value = request.url
            return (200, #"{"hits":[]}"#)
        }
        let client = HNAlgoliaClient(session: session)
        let now = Int(Date().timeIntervalSince1970)
        let numericFilters = "created_at_i>\(now - 86400)"

        _ = try await client.search(query: "moderate alcohol",
                                    tag: .story,
                                    hitsPerPage: 6,
                                    numericFilters: numericFilters)

        let url = try #require(captured.value)
        let comps = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(url.host == "hn.algolia.com")
        #expect(url.path == "/api/v1/search")

        let items = comps.queryItems ?? []
        func param(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(param("query") == "moderate alcohol")
        #expect(param("tags") == "story")
        #expect(param("hitsPerPage") == "6")
        #expect(param("numericFilters") == numericFilters)
    }

    @Test func userCommentsHitsAuthorTag() async throws {
        final class Box<T: Sendable>: @unchecked Sendable { var value: T?; init() {} }
        let captured = Box<URL>()

        let session = HNTestURLProtocol.makeSession { request in
            captured.value = request.url
            return (200, #"{"hits":[]}"#)
        }
        let client = HNAlgoliaClient(session: session)

        _ = try await client.userComments(username: "pg", hitsPerPage: 100)

        let url = try #require(captured.value)
        let comps = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = comps.queryItems ?? []
        func param(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(param("tags") == "comment,author_pg")
        #expect(param("hitsPerPage") == "100")
    }

    // MARK: - Wire recording

    @Test func recordsHTTPCaptureWhenRecorderSupplied() async throws {
        let session = HNTestURLProtocol.makeSession(status: 200, body: #"{"hits":[]}"#)
        let recorder = WireRecorder()
        let client = HNAlgoliaClient(session: session, recorder: recorder)

        _ = try await client.search(query: "x",
                                    tag: .story,
                                    hitsPerPage: 5,
                                    numericFilters: nil)

        let snap = await recorder.snapshot()
        #expect(snap.httpCalls.count == 1)
        let call = snap.httpCalls[0]
        #expect(call.platform == .hackerNews)
        #expect(call.statusCode == 200)
        if case .discovery(let phrase) = call.kind {
            #expect(phrase == "x")
        } else {
            #expect(Bool(false), "Expected .discovery kind, got \(call.kind)")
        }
    }

    // MARK: - Error handling

    @Test func malformedJSONThrowsDecoding() async throws {
        let session = HNTestURLProtocol.makeSession(status: 200, body: "not json at all }{")
        let client = HNAlgoliaClient(session: session)

        do {
            _ = try await client.search(query: "q",
                                        tag: .story,
                                        hitsPerPage: 5,
                                        numericFilters: nil)
            #expect(Bool(false), "Expected HNAlgoliaError.decoding to be thrown")
        } catch let err as HNAlgoliaError {
            if case .decoding = err {
                // Correct — test passes.
            } else {
                #expect(Bool(false), "Wrong HNAlgoliaError case: \(err)")
            }
        }
    }
}
