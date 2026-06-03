import Foundation

struct LLMMessage: Codable, Equatable, Sendable {
    let role: ChatRole
    let content: String
}

struct LLMOptions: Sendable {
    var model: String
    var maxTokens: Int = 4096
    var temperature: Double = 0.7
    /// When non-nil, the provider must constrain its output to this JSON schema.
    var jsonSchema: Data?
    /// When non-nil, an explicit system prompt that precedes the message list.
    var systemPrompt: String?
}

struct LLMResponse: Sendable {
    let content: String
    let stopReason: String?
}

enum LLMChunk: Sendable {
    case textDelta(String)
    case done(stopReason: String?)
}
