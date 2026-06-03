import Foundation

actor HNActivityService {
    private let client: HNAlgoliaClient

    init(client: HNAlgoliaClient) {
        self.client = client
    }

    func fetchRecentComments(username: String, limit: Int = 100) async throws -> [Comment] {
        let hits = try await client.userComments(username: username, hitsPerPage: limit)
        return hits.compactMap { hit in
            guard let body = hit.commentText, !body.isEmpty else { return nil }
            return Comment(
                id: hit.objectID,
                platform: .hackerNews,
                author: hit.author,
                body: body,
                score: hit.points ?? 0,
                createdUTC: Date(timeIntervalSince1970: TimeInterval(hit.createdAtI)),
                permalink: HNItemPermalinkParser.url(id: hit.objectID),
                parentID: hit.parentID.map(String.init),
                threadID: hit.storyID.map(String.init)
            )
        }
    }
}
