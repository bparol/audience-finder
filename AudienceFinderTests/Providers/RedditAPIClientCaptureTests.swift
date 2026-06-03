import Testing
import Foundation
@testable import AudienceFinder

@Suite("RedditAPIClient — wire capture")
struct RedditAPIClientCaptureTests {

    @Test func searchPostsRecordsDiscoveryCaptureWith200() async throws {
        let body = """
        {"data":{"children":[]}}
        """
        let session = StubURLProtocol.makeSession(status: 200, body: body)
        let recorder = WireRecorder()
        let client = RedditAPIClient(session: session, recorder: recorder)

        _ = try? await client.searchPosts(query: "test",
                                           subreddit: nil,
                                           limit: 3,
                                           timeWindow: "year",
                                           recordingPhrase: "test phrase")

        let snap = await recorder.snapshot()
        #expect(snap.httpCalls.count == 1)
        let call = snap.httpCalls[0]
        if case .discovery(let phrase) = call.kind { #expect(phrase == "test phrase") } else { #expect(Bool(false), "wrong kind") }
        #expect(call.method == "GET")
        #expect(call.statusCode == 200)
        #expect(call.responseBody.contains("children"))
    }

    @Test func searchPostsWithNilPhraseDoesNotRecord() async throws {
        let body = """
        {"data":{"children":[]}}
        """
        let session = StubURLProtocol.makeSession(status: 200, body: body)
        let recorder = WireRecorder()
        let client = RedditAPIClient(session: session, recorder: recorder)

        _ = try? await client.searchPosts(query: "test",
                                           subreddit: nil,
                                           limit: 3,
                                           timeWindow: "year",
                                           recordingPhrase: nil)

        let snap = await recorder.snapshot()
        #expect(snap.httpCalls.isEmpty)
    }

    @Test func searchPostsRecordsNon2xxStatusAndBody() async throws {
        let body = """
        {"message":"rate limited","error":429}
        """
        let session = StubURLProtocol.makeSession(status: 429, body: body)
        let recorder = WireRecorder()
        let client = RedditAPIClient(session: session, recorder: recorder)

        _ = try? await client.searchPosts(query: "x",
                                           subreddit: nil,
                                           recordingPhrase: "x")

        let snap = await recorder.snapshot()
        // Internal 429 retry is one extra hit before throwing rateLimited;
        // we just confirm at least one capture has status 429.
        let any429 = snap.httpCalls.contains { $0.statusCode == 429 }
        #expect(any429)
    }
}

/// Test-local URLProtocol returning a single canned (status, body) pair.
/// Used by both RedditAPIClientCaptureTests and ClaudeLLMProviderCaptureTests.
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var status: Int = 200
    nonisolated(unsafe) static var body: String = ""

    static func makeSession(status: Int, body: String) -> URLSession {
        Self.status = status
        Self.body = body
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url ?? URL(string: "https://example.com")!
        let resp = HTTPURLResponse(url: url, statusCode: Self.status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
