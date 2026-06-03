import Foundation
import SwiftData

@Model
final class SearchResult {
    @Attribute(.unique) var id: UUID = UUID()
    var postID: String = ""
    @Attribute(originalName: "subreddit") var sourceLabel: String = ""
    var title: String = ""
    var permalink: String = ""
    var score: Int = 0
    var numComments: Int = 0
    var postBody: String = ""
    var postAuthor: String?
    var postCreatedUTC: Date?
    var matchedTopic: String?
    var orderIndex: Int = 0
    /// Platform discriminator. Stored as the raw value of `SearchPlatform`.
    /// Defaults to `.reddit` so existing rows read back correctly under v2.
    var platform: String = SearchPlatform.reddit.rawValue

    @Relationship(deleteRule: .cascade, inverse: \SelectedQuoteEntity.result)
    var quotes: [SelectedQuoteEntity] = []
    var run: SearchRun?

    init(id: UUID = UUID(),
         postID: String,
         sourceLabel: String,
         title: String,
         permalink: String,
         score: Int,
         numComments: Int,
         postBody: String,
         postAuthor: String?,
         postCreatedUTC: Date?,
         matchedTopic: String?,
         orderIndex: Int,
         platform: SearchPlatform = .reddit) {
        self.id = id
        self.postID = postID
        self.sourceLabel = sourceLabel
        self.title = title
        self.permalink = permalink
        self.score = score
        self.numComments = numComments
        self.postBody = postBody
        self.postAuthor = postAuthor
        self.postCreatedUTC = postCreatedUTC
        self.matchedTopic = matchedTopic
        self.orderIndex = orderIndex
        self.platform = platform.rawValue
    }

    var platformValue: SearchPlatform {
        SearchPlatform(rawValue: platform) ?? .reddit
    }
}
