import Foundation

struct ClaudeLLMProvider: LLMProvider, Sendable {
    let id: LLMProviderID = .claude

    /// Anthropic API endpoint.
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    /// Required `anthropic-version` header value.
    static let apiVersion = "2023-06-01"

    private let apiKey: String
    private let session: URLSession
    private let recorder: WireRecorder?

    init(apiKey: String, session: URLSession = .shared, recorder: WireRecorder? = nil) {
        self.apiKey = apiKey
        self.session = session
        self.recorder = recorder
    }

    func chat(_ messages: [LLMMessage], options: LLMOptions) async throws -> LLMResponse {
        try await chat(messages, options: options, retriesRemaining: 1)
    }

    private func chat(_ messages: [LLMMessage],
                       options: LLMOptions,
                       retriesRemaining: Int) async throws -> LLMResponse {
        AppLog.providers.info("ClaudeLLM.chat — model=\(options.model, privacy: .public) messages=\(messages.count, privacy: .public) max_tokens=\(options.maxTokens, privacy: .public)")
        guard !apiKey.isEmpty else {
            AppLog.providers.error("ClaudeLLM.chat — missing API key")
            throw ProviderError.missingCredentials(provider: "Claude")
        }

        var req = URLRequest(url: Self.endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        req.httpBody = try Self.buildBody(messages: messages, options: options)

        AppLog.providers.info("ClaudeLLM.chat — POST \(Self.endpoint.absoluteString, privacy: .public)")
        let started = Date()
        let userTexts = messages.filter { $0.role == .user }.map(\.content)
        let optionsCapture = LLMOptionsCapture(
            model: options.model,
            maxTokens: options.maxTokens,
            temperature: options.temperature
        )

        do {
            let (data, response) = try await session.data(for: req)
            let took = Date().timeIntervalSince(started)
            guard let http = response as? HTTPURLResponse else {
                await recorder?.recordLLM(.init(
                    id: UUID(),
                    providerID: "claude",
                    modelID: options.model,
                    systemPrompt: options.systemPrompt,
                    userMessages: userTexts,
                    options: optionsCapture,
                    url: Self.endpoint,
                    statusCode: nil,
                    responseBody: "",
                    errorDescription: "non-HTTP response",
                    timestamp: started,
                    elapsed: took
                ))
                AppLog.providers.error("ClaudeLLM.chat — non-HTTP response")
                throw ProviderError.invalidResponse(detail: "non-HTTP response")
            }

            let body = String(data: data, encoding: .utf8) ?? "(non-UTF8 \(data.count) bytes)"
            await recorder?.recordLLM(.init(
                id: UUID(),
                providerID: "claude",
                modelID: options.model,
                systemPrompt: options.systemPrompt,
                userMessages: userTexts,
                options: optionsCapture,
                url: Self.endpoint,
                statusCode: http.statusCode,
                responseBody: body,
                errorDescription: nil,
                timestamp: started,
                elapsed: took
            ))
            AppLog.providers.info("ClaudeLLM.chat — status=\(http.statusCode, privacy: .public) elapsed=\(took, privacy: .public)s bytes=\(data.count, privacy: .public)")

            switch http.statusCode {
            case 200...299:
                return try Self.parseResponse(data)
            case 401:
                AppLog.providers.error("ClaudeLLM.chat — 401 invalid credentials")
                throw ProviderError.invalidCredentials(provider: "Claude")
            case 429:
                let retry = (http.value(forHTTPHeaderField: "retry-after").flatMap(Double.init))
                AppLog.providers.error("ClaudeLLM.chat — 429 rate limited retry-after=\(retry ?? -1, privacy: .public)")
                if retriesRemaining > 0 {
                    let waitSec = min(max(retry ?? 5, 3), 60)
                    AppLog.providers.info("ClaudeLLM.chat — backing off \(waitSec, privacy: .public)s then retrying")
                    try? await Task.sleep(nanoseconds: UInt64(waitSec * 1_000_000_000))
                    return try await chat(messages, options: options, retriesRemaining: retriesRemaining - 1)
                }
                throw ProviderError.rateLimited(retryAfter: retry)
            default:
                AppLog.providers.error("ClaudeLLM.chat — HTTP \(http.statusCode, privacy: .public): \(body.prefix(500), privacy: .public)")
                throw ProviderError.invalidResponse(detail: "HTTP \(http.statusCode): \(body.prefix(500))")
            }
        } catch let err where !(err is ProviderError) {
            let took = Date().timeIntervalSince(started)
            await recorder?.recordLLM(.init(
                id: UUID(),
                providerID: "claude",
                modelID: options.model,
                systemPrompt: options.systemPrompt,
                userMessages: userTexts,
                options: optionsCapture,
                url: Self.endpoint,
                statusCode: nil,
                responseBody: "",
                errorDescription: err.localizedDescription,
                timestamp: started,
                elapsed: took
            ))
            throw err
        }
    }

    static func buildBody(messages: [LLMMessage], options: LLMOptions) throws -> Data {
        var dict: [String: Any] = [
            "model": options.model,
            "max_tokens": options.maxTokens,
            "temperature": options.temperature,
            "messages": messages
                .filter { $0.role != .system } // system goes in top-level "system" field
                .map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        if let sys = options.systemPrompt, !sys.isEmpty {
            dict["system"] = sys
        }
        return try JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys])
    }

    static func parseResponse(_ data: Data) throws -> LLMResponse {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderError.decoding(detail: "non-JSON response")
        }
        let stopReason = json["stop_reason"] as? String
        guard let contentBlocks = json["content"] as? [[String: Any]] else {
            throw ProviderError.decoding(detail: "missing content array")
        }
        let text = contentBlocks
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "")
        return LLMResponse(content: text, stopReason: stopReason)
    }
}
