import Testing
import Foundation
@testable import AudienceFinder

/// Smoke tests verifying that `AppContainer.makeRecorderAwareSearchEngine`
/// returns the correct concrete engine type for each `SearchPlatform`.
@Suite("AppContainer engine factory")
@MainActor
struct EngineFactoryTests {

    @Test func redditPlatformReturnsRedditSearchEngine() async {
        let container = AppContainer()
        let recorder = WireRecorder()
        let engine = await container.makeRecorderAwareSearchEngine(recorder: recorder, platform: .reddit)
        #expect(engine is RedditSearchEngine)
    }

    @Test func hackerNewsPlatformReturnsHackerNewsSearchEngine() async {
        let container = AppContainer()
        let recorder = WireRecorder()
        let engine = await container.makeRecorderAwareSearchEngine(recorder: recorder, platform: .hackerNews)
        #expect(engine is HackerNewsSearchEngine)
    }
}
