import Foundation

/// HN Algolia search client. Free public API; no auth.
actor HNAlgoliaClient {
    static let baseURL = URL(string: "https://hn.algolia.com/api/v1")!
    static let userAgent = "AudienceFinder/0.1 (macOS)"

    private let session: URLSession
    private let decoder: JSONDecoder
    private let recorder: WireRecorder?

    private let minGapSeconds: TimeInterval = 0.3
    private var lastRequestAt: Date = .distantPast

    init(session: URLSession = .shared, recorder: WireRecorder? = nil) {
        self.session = session
        self.decoder = JSONDecoder()
        self.recorder = recorder
    }

    func search(query: String,
                tag: HNTag,
                hitsPerPage: Int,
                numericFilters: String?) async throws -> [HNAlgoliaHit] {
        var comps = URLComponents(url: Self.baseURL.appendingPathComponent("search"),
                                   resolvingAgainstBaseURL: false)!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "tags", value: tag.rawValue),
            URLQueryItem(name: "hitsPerPage", value: String(hitsPerPage))
        ]
        if let nf = numericFilters {
            items.append(URLQueryItem(name: "numericFilters", value: nf))
        }
        comps.queryItems = items
        guard let url = comps.url else { throw HNAlgoliaError.badURL }
        return try await fetchSearch(url: url, kind: .discovery(phrase: query))
    }

    func userComments(username: String, hitsPerPage: Int = 100) async throws -> [HNAlgoliaHit] {
        var comps = URLComponents(url: Self.baseURL.appendingPathComponent("search"),
                                   resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "tags", value: "comment,author_\(username)"),
            URLQueryItem(name: "hitsPerPage", value: String(hitsPerPage))
        ]
        guard let url = comps.url else { throw HNAlgoliaError.badURL }
        return try await fetchSearch(url: url, kind: .userActivity(username: username))
    }

    private func fetchSearch(url: URL, kind: HTTPWireCapture.Kind) async throws -> [HNAlgoliaHit] {
        // Throttle.
        let elapsed = Date().timeIntervalSince(lastRequestAt)
        if elapsed < minGapSeconds {
            try? await Task.sleep(nanoseconds: UInt64((minGapSeconds - elapsed) * 1_000_000_000))
        }
        lastRequestAt = Date()

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let started = Date()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            let took = Date().timeIntervalSince(started)
            await recorder?.recordHTTP(.init(
                id: UUID(),
                platform: .hackerNews,
                kind: kind,
                url: url,
                method: "GET",
                statusCode: nil,
                responseBody: "",
                errorDescription: error.localizedDescription,
                timestamp: started,
                elapsed: took
            ))
            throw HNAlgoliaError.networkFailure(detail: error.localizedDescription)
        }
        let took = Date().timeIntervalSince(started)

        guard let http = response as? HTTPURLResponse else {
            await recorder?.recordHTTP(.init(
                id: UUID(),
                platform: .hackerNews,
                kind: kind,
                url: url,
                method: "GET",
                statusCode: nil,
                responseBody: "",
                errorDescription: "non-HTTP response",
                timestamp: started,
                elapsed: took
            ))
            throw HNAlgoliaError.networkFailure(detail: "non-HTTP response")
        }

        let body = String(data: data, encoding: .utf8) ?? "(non-UTF8 \(data.count) bytes)"
        await recorder?.recordHTTP(.init(
            id: UUID(),
            platform: .hackerNews,
            kind: kind,
            url: url,
            method: "GET",
            statusCode: http.statusCode,
            responseBody: body,
            errorDescription: nil,
            timestamp: started,
            elapsed: took
        ))

        guard (200..<300).contains(http.statusCode) else {
            throw HNAlgoliaError.http(status: http.statusCode, body: body)
        }
        do {
            return try decoder.decode(HNAlgoliaSearchResponse.self, from: data).hits
        } catch {
            throw HNAlgoliaError.decoding(detail: error.localizedDescription)
        }
    }
}
