import Testing
import Foundation
@testable import AudienceFinder

@Suite("ClaudeLLMProvider — wire capture")
struct ClaudeLLMProviderCaptureTests {

    @Test func chatRecordsSuccessCaptureWith200() async throws {
        let body = """
        {"content":[{"type":"text","text":"hi"}],"stop_reason":"end_turn"}
        """
        let session = StubURLProtocol.makeSession(status: 200, body: body)
        let recorder = WireRecorder()
        let provider = ClaudeLLMProvider(apiKey: "test-key", session: session, recorder: recorder)
        let messages = [LLMMessage(role: .user, content: "ping")]
        let options = LLMOptions(model: "claude-sonnet-4-6",
                                  maxTokens: 256,
                                  temperature: 0.2,
                                  jsonSchema: nil,
                                  systemPrompt: "be brief")

        _ = try await provider.chat(messages, options: options)

        let snap = await recorder.snapshot()
        let cap = try #require(snap.llmCalls.first)
        #expect(cap.providerID == "claude")
        #expect(cap.modelID == "claude-sonnet-4-6")
        #expect(cap.statusCode == 200)
        #expect(cap.systemPrompt == "be brief")
        #expect(cap.userMessages == ["ping"])
        #expect(cap.options.maxTokens == 256)
        #expect(cap.options.temperature == 0.2)
        #expect(cap.responseBody.contains("end_turn"))
    }

    @Test func chatWithoutRecorderDoesNotPanic() async throws {
        let body = """
        {"content":[{"type":"text","text":"ok"}],"stop_reason":"end_turn"}
        """
        let session = StubURLProtocol.makeSession(status: 200, body: body)
        let provider = ClaudeLLMProvider(apiKey: "test-key", session: session)
        let messages = [LLMMessage(role: .user, content: "ping")]
        let options = LLMOptions(model: "claude-sonnet-4-6", maxTokens: 256, temperature: 0.2, jsonSchema: nil, systemPrompt: nil)
        _ = try await provider.chat(messages, options: options)
        // No assertion — just verify the recorder-less path is fine.
    }
}
