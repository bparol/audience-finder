import Testing
import Foundation
@testable import AudienceFinder

@Suite("ClaudeLLMProvider")
struct ClaudeLLMProviderTests {
    @Test func parsesFixtureResponse() throws {
        let url = Bundle.module.url(forResource: "claude_refinement_response",
                                     withExtension: "json")!
        let data = try Data(contentsOf: url)

        let parsed = try ClaudeLLMProvider.parseResponse(data)
        #expect(parsed.stopReason == "end_turn")
        #expect(parsed.content.contains("Drafted a starting Problem definition"))
        #expect(parsed.content.contains("\"what\":\"People want to moderate, not eliminate.\""))
    }

    @Test func builderProducesAnthropicShapedBody() throws {
        let messages = [
            LLMMessage(role: .user, content: "Hello"),
            LLMMessage(role: .assistant, content: "Hi there"),
            LLMMessage(role: .user, content: "Refine please")
        ]
        let opts = LLMOptions(model: "claude-sonnet-4-6",
                              maxTokens: 1024,
                              temperature: 0.5,
                              jsonSchema: nil,
                              systemPrompt: "You are helpful.")

        let body = try ClaudeLLMProvider.buildBody(messages: messages, options: opts)
        let json = try JSONSerialization.jsonObject(with: body) as! [String: Any]
        #expect((json["model"] as? String) == "claude-sonnet-4-6")
        #expect((json["max_tokens"] as? Int) == 1024)
        #expect((json["temperature"] as? Double) == 0.5)
        #expect((json["system"] as? String) == "You are helpful.")

        let msgs = json["messages"] as! [[String: Any]]
        #expect(msgs.count == 3)
        #expect((msgs[0]["role"] as? String) == "user")
        #expect((msgs[1]["role"] as? String) == "assistant")
    }
}
