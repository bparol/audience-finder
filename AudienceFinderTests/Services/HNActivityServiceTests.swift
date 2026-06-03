import Testing
import Foundation
@testable import AudienceFinder

@Suite("HNActivityService")
struct HNActivityServiceTests {

    @Test func returnsMappedComments() async throws {
        let body = """
        {"hits":[
          {"objectID":"11","title":null,"author":"pg","points":2,"num_comments":null,"story_text":null,"comment_text":"my reply","story_id":42,"story_title":"Parent","parent_id":7,"created_at_i":1717000000,"_tags":["comment","author_pg"]}
        ]}
        """
        let session = HNTestURLProtocol.makeSession(status: 200, body: body)
        let client = HNAlgoliaClient(session: session, recorder: nil)
        let svc = HNActivityService(client: client)

        let comments = try await svc.fetchRecentComments(username: "pg", limit: 100)

        #expect(comments.count == 1)
        let c = comments[0]
        #expect(c.id == "11")
        #expect(c.platform == .hackerNews)
        #expect(c.author == "pg")
        #expect(c.body == "my reply")
        #expect(c.parentID == "7")
        #expect(c.threadID == "42")
        #expect(c.permalink == "https://news.ycombinator.com/item?id=11")
    }

    @Test func skipsStoryShapedHits() async throws {
        let body = """
        {"hits":[
          {"objectID":"50","title":"a story","author":"pg","points":1,"num_comments":0,"story_text":"x","comment_text":null,"story_id":null,"story_title":null,"parent_id":null,"created_at_i":1,"_tags":["story","author_pg"]}
        ]}
        """
        let session = HNTestURLProtocol.makeSession(status: 200, body: body)
        let client = HNAlgoliaClient(session: session, recorder: nil)
        let svc = HNActivityService(client: client)

        let comments = try await svc.fetchRecentComments(username: "pg", limit: 100)
        #expect(comments.isEmpty)
    }
}
