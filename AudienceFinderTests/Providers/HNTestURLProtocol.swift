import Foundation

/// URLProtocol stub for HNAlgoliaClient tests.
/// Supports a per-request responder closure so individual tests can inspect
/// the request URL and return tailored (status, body) pairs.
/// Falls back to the class-level `defaultStatus`/`defaultBody` when no
/// responder is set.
final class HNTestURLProtocol: URLProtocol {

    // MARK: - Class-level state (nonisolated(unsafe) for Swift 6 sendability)

    nonisolated(unsafe) static var defaultStatus: Int = 200
    nonisolated(unsafe) static var defaultBody: String = #"{"hits":[]}"#

    /// When set, called on each intercepted request. The closure receives the
    /// `URLRequest` and returns `(statusCode, body)`. If nil, the defaults above
    /// are used. Reset to nil between tests.
    nonisolated(unsafe) static var responder: (@Sendable (URLRequest) -> (Int, String))? = nil

    // MARK: - Factory

    static func makeSession(status: Int = 200, body: String = #"{"hits":[]}"#) -> URLSession {
        Self.defaultStatus = status
        Self.defaultBody = body
        Self.responder = nil
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [HNTestURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    static func makeSession(responder: @escaping @Sendable (URLRequest) -> (Int, String)) -> URLSession {
        Self.defaultStatus = 200
        Self.defaultBody = #"{"hits":[]}"#
        Self.responder = responder
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [HNTestURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    // MARK: - URLProtocol

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (status, body): (Int, String)
        if let r = Self.responder {
            (status, body) = r(request)
        } else {
            (status, body) = (Self.defaultStatus, Self.defaultBody)
        }
        let url = request.url ?? URL(string: "https://hn.algolia.com")!
        let resp = HTTPURLResponse(url: url,
                                   statusCode: status,
                                   httpVersion: "HTTP/1.1",
                                   headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
