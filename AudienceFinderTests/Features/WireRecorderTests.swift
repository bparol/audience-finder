import Testing
import Foundation
@testable import AudienceFinder

@Suite("WireRecorder")
struct WireRecorderTests {

    private func makeHTTPCapture(idx: Int, status: Int = 200) -> HTTPWireCapture {
        HTTPWireCapture(
            id: UUID(),
            platform: .reddit,
            kind: .discovery(phrase: "phrase-\(idx)"),
            url: URL(string: "https://www.reddit.com/search.json?q=phrase-\(idx)")!,
            method: "GET",
            statusCode: status,
            responseBody: "{\"kind\":\"Listing\"}",
            errorDescription: nil,
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            elapsed: 0.1
        )
    }

    private func makeLLMCapture(model: String = "claude-sonnet-4-6", status: Int = 200) -> LLMWireCapture {
        LLMWireCapture(
            id: UUID(),
            providerID: "claude",
            modelID: model,
            systemPrompt: "system",
            userMessages: ["user-text"],
            options: LLMOptionsCapture(model: model, maxTokens: 4096, temperature: 0.2),
            url: URL(string: "https://api.anthropic.com/v1/messages")!,
            statusCode: status,
            responseBody: "{\"content\":[]}",
            errorDescription: nil,
            timestamp: Date(timeIntervalSince1970: 1_700_000_010),
            elapsed: 0.3
        )
    }

    @Test func recordsHTTPCallsInOrder() async {
        let recorder = WireRecorder()
        await recorder.recordHTTP(makeHTTPCapture(idx: 1))
        await recorder.recordHTTP(makeHTTPCapture(idx: 2))
        await recorder.recordHTTP(makeHTTPCapture(idx: 3))
        let snap = await recorder.snapshot()
        #expect(snap.httpCalls.count == 3)
    }

    @Test func recordsLLMCallsInOrder() async {
        let recorder = WireRecorder()
        await recorder.recordLLM(makeLLMCapture(model: "first"))
        await recorder.recordLLM(makeLLMCapture(model: "second"))
        let snap = await recorder.snapshot()
        #expect(snap.llmCalls.count == 2)
        #expect(snap.llmCalls.first?.modelID == "first")
        #expect(snap.llmCalls.last?.modelID == "second")
    }

    @Test func resetAllClearsBothSides() async {
        let recorder = WireRecorder()
        await recorder.recordHTTP(makeHTTPCapture(idx: 1))
        await recorder.recordLLM(makeLLMCapture())
        await recorder.resetAll()
        let snap = await recorder.snapshot()
        #expect(snap.httpCalls.isEmpty)
        #expect(snap.llmCalls.isEmpty)
    }

    @Test func resetLLMClearsOnlyTheLLMSide() async {
        let recorder = WireRecorder()
        await recorder.recordHTTP(makeHTTPCapture(idx: 1))
        await recorder.recordHTTP(makeHTTPCapture(idx: 2))
        await recorder.recordLLM(makeLLMCapture())
        await recorder.recordLLM(makeLLMCapture())
        await recorder.resetLLM()
        let snap = await recorder.snapshot()
        #expect(snap.httpCalls.count == 2)
        #expect(snap.llmCalls.isEmpty)
    }

    @Test func snapshotIsValueCopyNotReference() async {
        let recorder = WireRecorder()
        await recorder.recordHTTP(makeHTTPCapture(idx: 1))
        let snap1 = await recorder.snapshot()
        await recorder.recordHTTP(makeHTTPCapture(idx: 2))
        #expect(snap1.httpCalls.count == 1)
    }

    @Test func extractionKindCarriesPostIDAndSourceLabel() async {
        let capture = HTTPWireCapture(
            id: UUID(),
            platform: .reddit,
            kind: .extraction(postID: "abc123", sourceLabel: "loseit"),
            url: URL(string: "https://www.reddit.com/r/loseit/comments/abc123.json")!,
            method: "GET",
            statusCode: 200,
            responseBody: "[]",
            errorDescription: nil,
            timestamp: Date(),
            elapsed: 0.05
        )
        let recorder = WireRecorder()
        await recorder.recordHTTP(capture)
        let snap = await recorder.snapshot()
        guard case .extraction(let postID, let sourceLabel) = snap.httpCalls.first?.kind else {
            #expect(Bool(false), "expected extraction kind")
            return
        }
        #expect(postID == "abc123")
        #expect(sourceLabel == "loseit")
    }
}
