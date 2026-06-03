import Testing
import Foundation
import SwiftData
@testable import AudienceFinder

@Suite("LocalRepositorySearch")
struct LocalRepositorySearchTests {
    private func makeRepoWithProject() async throws -> (LocalRepository, ProjectRecord) {
        let container = try PersistenceContainer.makeContainer(mode: .inMemory)
        let repo = LocalRepository(container: container)
        let project = try await repo.createProject(name: "P", description: nil)
        return (repo, project)
    }

    private func sampleRun() -> SearchRunRecord {
        let q1 = SelectedQuote(kind: .post,
                                itemID: "abc123",
                                author: "userA",
                                body: "post body",
                                permalink: "/r/loseit/comments/abc123/",
                                score: 42,
                                rationale: "specific personal frustration",
                                matchedTopic: "moderate alcohol")
        let q2 = SelectedQuote(kind: .comment,
                                itemID: "c1",
                                author: "userB",
                                body: "comment body",
                                permalink: "/r/loseit/comments/abc123/c1/",
                                score: 7,
                                rationale: "names the alternative they tried",
                                matchedTopic: "moderate alcohol")
        let result = SearchResultRecord(
            id: UUID(),
            platform: .reddit,
            postID: "abc123",
            sourceLabel: "loseit",
            title: "Trying to moderate",
            permalink: "/r/loseit/comments/abc123/",
            score: 42,
            numComments: 18,
            postBody: "I keep slipping after a few days",
            postAuthor: "userA",
            postCreatedUTC: Date(timeIntervalSince1970: 1_699_900_000),
            matchedTopic: "moderate alcohol",
            quotes: [q1, q2]
        )
        return SearchRunRecord(id: UUID(), ranAt: Date(timeIntervalSince1970: 1_700_000_000), results: [result])
    }

    @Test func persistSearchRunRoundTrips() async throws {
        let (repo, project) = try await makeRepoWithProject()
        let run = sampleRun()
        try await repo.persistSearchRun(projectID: project.id, run: run)

        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.latestSearch?.results.count == 1)
        let result = try #require(reloaded?.latestSearch?.results.first)
        #expect(result.sourceLabel == "loseit")
        #expect(result.quotes.count == 2)
        #expect(result.quotes[0].body == "post body")
        #expect(result.quotes[1].kind == .comment)
        #expect(reloaded?.latestSearch?.ranAt == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func clearSearchRunRemovesAllRuns() async throws {
        let (repo, project) = try await makeRepoWithProject()
        try await repo.persistSearchRun(projectID: project.id, run: sampleRun())
        try await repo.persistSearchRun(projectID: project.id, run: secondRun(postID: "later1", ranAt: 1_700_001_000))
        try await repo.clearSearchRun(projectID: project.id)

        let history = try await repo.loadSearchHistory(projectID: project.id)
        #expect(history.current == nil)
        #expect(history.past.isEmpty)
    }

    @Test func persistSearchRunAppendsRatherThanReplaces() async throws {
        let (repo, project) = try await makeRepoWithProject()
        try await repo.persistSearchRun(projectID: project.id, run: sampleRun())

        let newRun = secondRun(postID: "xyz999", ranAt: 1_700_001_000)
        try await repo.persistSearchRun(projectID: project.id, run: newRun)

        // Snapshot still exposes newest as latestSearch (back-compat).
        let reloaded = try await repo.loadProject(id: project.id)
        #expect(reloaded?.latestSearch?.results.count == 1)
        #expect(reloaded?.latestSearch?.results.first?.postID == "xyz999")
        #expect(reloaded?.latestSearch?.ranAt == Date(timeIntervalSince1970: 1_700_001_000))

        // But the older run is preserved in history.
        let history = try await repo.loadSearchHistory(projectID: project.id)
        #expect(history.current?.results.first?.postID == "xyz999")
        #expect(history.past.count == 1)
        #expect(history.past.first?.postID == "abc123")
    }

    @Test func loadSearchHistory_emptyProject() async throws {
        let (repo, project) = try await makeRepoWithProject()
        let history = try await repo.loadSearchHistory(projectID: project.id)
        #expect(history.current == nil)
        #expect(history.past.isEmpty)
    }

    @Test func loadSearchHistory_singleRun() async throws {
        let (repo, project) = try await makeRepoWithProject()
        try await repo.persistSearchRun(projectID: project.id, run: sampleRun())

        let history = try await repo.loadSearchHistory(projectID: project.id)
        #expect(history.current?.results.first?.postID == "abc123")
        #expect(history.past.isEmpty)
    }

    @Test func loadSearchHistory_dedupesByPostID() async throws {
        let (repo, project) = try await makeRepoWithProject()
        // Older: posts [abc123 (sampleRun), older2]
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_000_000, results: [
                makeResult(postID: "abc123", permalink: "/r/x/comments/abc123/"),
                makeResult(postID: "older2", permalink: "/r/x/comments/older2/")
            ])
        )
        // Newer: posts [abc123 (same as older), newer1] — current run.
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_001_000, results: [
                makeResult(postID: "abc123", permalink: "/r/x/comments/abc123/"),
                makeResult(postID: "newer1", permalink: "/r/x/comments/newer1/")
            ])
        )

        let history = try await repo.loadSearchHistory(projectID: project.id)
        #expect(history.current?.results.map(\.postID).sorted() == ["abc123", "newer1"])
        // abc123 is in current → excluded from past. older2 survives.
        #expect(history.past.map(\.postID) == ["older2"])
    }

    @Test func loadSearchHistory_dedupesByPostID_acrossOlderRuns() async throws {
        let (repo, project) = try await makeRepoWithProject()
        // Oldest: dupe + uniqueOldest
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_000_000, results: [
                makeResult(postID: "dupe", permalink: "/r/x/comments/dupe/", title: "OLD"),
                makeResult(postID: "uniqueOldest", permalink: "/r/x/comments/uniqueOldest/")
            ])
        )
        // Middle: dupe again with different title (should win over oldest)
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_001_000, results: [
                makeResult(postID: "dupe", permalink: "/r/x/comments/dupe/", title: "MID")
            ])
        )
        // Newest (current): no dupe
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_002_000, results: [
                makeResult(postID: "newest", permalink: "/r/x/comments/newest/")
            ])
        )

        let history = try await repo.loadSearchHistory(projectID: project.id)
        #expect(history.current?.results.map(\.postID) == ["newest"])
        // Newest occurrence wins → "dupe" carries the MID title (from the middle run).
        let dupeResult = history.past.first(where: { $0.postID == "dupe" })
        #expect(dupeResult?.title == "MID")
        // Both unique-past entries appear, dupe appears once.
        #expect(Set(history.past.map(\.postID)) == ["dupe", "uniqueOldest"])
    }

    @Test func loadSearchHistory_dedupesByPermalink() async throws {
        let (repo, project) = try await makeRepoWithProject()
        // Older has a result with a permalink that the current run will also have,
        // but with a different postID (rare but possible).
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_000_000, results: [
                makeResult(postID: "oldID", permalink: "/r/x/comments/shared/")
            ])
        )
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_001_000, results: [
                makeResult(postID: "newID", permalink: "/r/x/comments/shared/")
            ])
        )

        let history = try await repo.loadSearchHistory(projectID: project.id)
        #expect(history.current?.results.first?.postID == "newID")
        // Permalink collision → older excluded from past.
        #expect(history.past.isEmpty)
    }

    @Test func loadSearchHistory_emptyPermalinksDoNotMergeDistinctPostIDs() async throws {
        let (repo, project) = try await makeRepoWithProject()
        // Older run has two results that both happen to have empty permalinks but
        // different postIDs. They must NOT dedupe against each other.
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_000_000, results: [
                makeResult(postID: "a", permalink: ""),
                makeResult(postID: "b", permalink: "")
            ])
        )
        // Newer run picks a third, distinct post (also empty permalink).
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_001_000, results: [
                makeResult(postID: "c", permalink: "")
            ])
        )

        let history = try await repo.loadSearchHistory(projectID: project.id)
        #expect(history.current?.results.map(\.postID) == ["c"])
        #expect(Set(history.past.map(\.postID)) == ["a", "b"])
    }

    @Test func loadSearchHistory_emptyCurrentResultsKeepsPastVisible() async throws {
        let (repo, project) = try await makeRepoWithProject()
        try await repo.persistSearchRun(projectID: project.id, run: sampleRun())
        // Newest run was run-but-empty (Claude kept zero quotes).
        try await repo.persistSearchRun(
            projectID: project.id,
            run: makeRun(ranAt: 1_700_001_000, results: [])
        )

        let history = try await repo.loadSearchHistory(projectID: project.id)
        #expect(history.current?.results.isEmpty == true)
        #expect(history.past.map(\.postID) == ["abc123"])
    }

    // MARK: - Helpers

    private func secondRun(postID: String, ranAt: TimeInterval) -> SearchRunRecord {
        SearchRunRecord(
            id: UUID(),
            ranAt: Date(timeIntervalSince1970: ranAt),
            results: [
                SearchResultRecord(id: UUID(),
                                    platform: .reddit,
                                    postID: postID,
                                    sourceLabel: "cutdowndrinking",
                                    title: "different",
                                    permalink: "/r/cutdowndrinking/comments/\(postID)/",
                                    score: 5,
                                    numComments: 3,
                                    postBody: "",
                                    postAuthor: nil,
                                    postCreatedUTC: nil,
                                    matchedTopic: nil,
                                    quotes: [])
            ]
        )
    }

    private func makeRun(ranAt: TimeInterval, results: [SearchResultRecord]) -> SearchRunRecord {
        SearchRunRecord(id: UUID(), ranAt: Date(timeIntervalSince1970: ranAt), results: results)
    }

    private func makeResult(postID: String, permalink: String, title: String = "T") -> SearchResultRecord {
        SearchResultRecord(
            id: UUID(),
            platform: .reddit,
            postID: postID,
            sourceLabel: "x",
            title: title,
            permalink: permalink,
            score: 1,
            numComments: 0,
            postBody: "",
            postAuthor: nil,
            postCreatedUTC: nil,
            matchedTopic: nil,
            quotes: []
        )
    }
}
