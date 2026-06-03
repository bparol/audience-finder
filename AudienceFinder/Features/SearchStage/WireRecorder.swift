import Foundation

// MARK: - Capture types

struct LLMOptionsCapture: Sendable, Equatable {
    let model: String
    let maxTokens: Int
    let temperature: Double
}

struct HTTPWireCapture: Sendable, Identifiable, Equatable {
    enum Kind: Sendable, Equatable, Hashable {
        case discovery(phrase: String)
        case extraction(postID: String, sourceLabel: String)
        case userActivity(username: String)
        case threadContext(postID: String, sourceLabel: String)
    }
    let id: UUID
    let platform: SearchPlatform
    let kind: Kind
    let url: URL
    let method: String
    let statusCode: Int?
    let responseBody: String
    let errorDescription: String?
    let timestamp: Date
    let elapsed: TimeInterval
}

struct LLMWireCapture: Sendable, Equatable, Identifiable {
    let id: UUID
    let providerID: String
    let modelID: String
    let systemPrompt: String?
    let userMessages: [String]
    let options: LLMOptionsCapture
    let url: URL
    let statusCode: Int?
    let responseBody: String
    let errorDescription: String?
    let timestamp: Date
    let elapsed: TimeInterval
}

struct WireRunCapture: Sendable, Equatable {
    let httpCalls: [HTTPWireCapture]
    let llmCalls: [LLMWireCapture]
}

// MARK: - Actor

actor WireRecorder {
    private var httpCalls: [HTTPWireCapture] = []
    private var llmCalls: [LLMWireCapture] = []

    func recordHTTP(_ capture: HTTPWireCapture) {
        httpCalls.append(capture)
    }

    func recordLLM(_ capture: LLMWireCapture) {
        llmCalls.append(capture)
    }

    func resetAll() {
        httpCalls = []
        llmCalls = []
    }

    /// Reset only the LLM portion; HTTP captures stay. Called at retryLLMStage entry.
    func resetLLM() {
        llmCalls = []
    }

    func resetHTTP() {
        httpCalls = []
    }

    /// Immutable copy of the current state.
    func snapshot() -> WireRunCapture {
        WireRunCapture(httpCalls: httpCalls, llmCalls: llmCalls)
    }
}
