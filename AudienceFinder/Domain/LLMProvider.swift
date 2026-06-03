import Foundation

enum LLMProviderID: String, Codable, CaseIterable, Sendable {
    case claude
    case openai
    case perplexity
    case ollama
    case apple
}

protocol LLMProvider: Sendable {
    var id: LLMProviderID { get }

    /// Synchronous (one-shot) chat. Required for structured-output calls in the
    /// conversational refinement loop.
    func chat(_ messages: [LLMMessage], options: LLMOptions) async throws -> LLMResponse

    /// Streaming version. Optional — Plan 1 uses `chat` only.
    func stream(_ messages: [LLMMessage], options: LLMOptions) -> AsyncThrowingStream<LLMChunk, Error>
}

extension LLMProvider {
    /// Default no-stream fallback — providers without native streaming can rely on this.
    func stream(_ messages: [LLMMessage], options: LLMOptions) -> AsyncThrowingStream<LLMChunk, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let response = try await chat(messages, options: options)
                    continuation.yield(.textDelta(response.content))
                    continuation.yield(.done(stopReason: response.stopReason))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}
