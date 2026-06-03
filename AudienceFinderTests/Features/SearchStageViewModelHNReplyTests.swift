import Testing
import Foundation
@testable import AudienceFinder

@MainActor
@Suite("SearchStageViewModel — platform-aware reply lookups")
struct SearchStageViewModelHNReplyTests {

    @Test func hasUserRepliedRespectsPlatform() async throws {
        let vm = try await makeVM()

        vm.userCommentsByID["rA"] = Comment(
            id: "rA", platform: .reddit,
            author: "me", body: "x", score: 1,
            createdUTC: Date(), permalink: nil,
            parentID: "rPost", threadID: "rPost"
        )
        vm.userCommentsByID["hA"] = Comment(
            id: "hA", platform: .hackerNews,
            author: "me", body: "y", score: 1,
            createdUTC: Date(), permalink: nil,
            parentID: "hPost", threadID: "hPost"
        )

        let redditResult   = makeResult(platform: .reddit,     postID: "rPost")
        let hnResult       = makeResult(platform: .hackerNews, postID: "hPost")
        let unrelatedHN    = makeResult(platform: .hackerNews, postID: "different")

        #expect(vm.hasUserReplied(in: redditResult) == true)
        #expect(vm.hasUserReplied(in: hnResult) == true)
        #expect(vm.hasUserReplied(in: unrelatedHN) == false)
    }

    @Test func crossPlatformIdCollisionDoesNotLeak() async throws {
        let vm = try await makeVM()

        // Two different cache entries both keyed semantically by id "5",
        // distinguished by platform. Cache map uses distinct keys; the
        // platform field on the Comment value disambiguates the match.
        vm.userCommentsByID["5-reddit"] = Comment(
            id: "5", platform: .reddit,
            author: "me", body: "r", score: 1,
            createdUTC: Date(), permalink: nil,
            parentID: "post5", threadID: "post5"
        )
        vm.userCommentsByID["5-hn"] = Comment(
            id: "5", platform: .hackerNews,
            author: "me", body: "h", score: 1,
            createdUTC: Date(), permalink: nil,
            parentID: "post5", threadID: "post5"
        )

        let redditResult = makeResult(platform: .reddit,     postID: "post5")
        let hnResult     = makeResult(platform: .hackerNews, postID: "post5")

        let r = vm.userReplies(in: redditResult)
        let h = vm.userReplies(in: hnResult)
        #expect(r.count == 1)
        #expect(r.first?.body == "r")
        #expect(h.count == 1)
        #expect(h.first?.body == "h")
    }

    @Test func userRepliesReplyingToParentRespectsPlatform() async throws {
        let vm = try await makeVM()

        vm.userCommentsByID["rA"] = Comment(
            id: "rA", platform: .reddit,
            author: "me", body: "reddit-reply", score: 1,
            createdUTC: Date(), permalink: nil,
            parentID: "quote1", threadID: "post1"
        )
        vm.userCommentsByID["hA"] = Comment(
            id: "hA", platform: .hackerNews,
            author: "me", body: "hn-reply", score: 1,
            createdUTC: Date(), permalink: nil,
            parentID: "quote1", threadID: "post1"
        )

        // Reddit result with parent quote "quote1" — should only see the
        // Reddit-platform reply, not the HN one.
        let redditResult = makeResult(platform: .reddit, postID: "post1")
        let onlyReddit = vm.userReplies(replyingTo: "quote1", in: redditResult)
        #expect(onlyReddit.count == 1)
        #expect(onlyReddit.first?.body == "reddit-reply")

        // HN result with same parent quote id — should only see the HN reply.
        let hnResult = makeResult(platform: .hackerNews, postID: "post1")
        let onlyHN = vm.userReplies(replyingTo: "quote1", in: hnResult)
        #expect(onlyHN.count == 1)
        #expect(onlyHN.first?.body == "hn-reply")
    }

    private func makeResult(platform: SearchPlatform, postID: String) -> SearchResultRecord {
        SearchResultRecord(
            id: UUID(),
            platform: platform,
            postID: postID,
            sourceLabel: "test",
            title: "t",
            permalink: "",
            score: 0,
            numComments: 0,
            postBody: "",
            postAuthor: nil,
            postCreatedUTC: nil,
            matchedTopic: nil,
            quotes: []
        )
    }

    @MainActor
    private func makeVM() async throws -> SearchStageViewModel {
        let container = try await SearchStageViewModelTests.makeTestContainer()
        let deps = SearchStageDependencies(
            loadProject:       { _ in nil },
            effectiveUsername: { _ in nil },
            gatherCandidates:  { _, _, _ in [] },
            selectQuotes:      { _, _, _ in [] },
            persistRun:        { _, _ in },
            loadSearchHistory: { _ in SearchHistoryRecord(current: nil, past: []) }
        )
        return SearchStageViewModel(projectID: UUID(), container: container, dependencies: deps)
    }
}
