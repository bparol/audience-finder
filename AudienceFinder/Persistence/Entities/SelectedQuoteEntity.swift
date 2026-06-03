import Foundation
import SwiftData

@Model
final class SelectedQuoteEntity {
    @Attribute(.unique) var id: UUID = UUID()
    var kindRaw: String = SelectedQuote.Kind.comment.rawValue
    @Attribute(originalName: "redditID") var itemID: String = ""
    var author: String?
    var body: String = ""
    var permalink: String?
    var score: Int = 0
    var rationale: String = ""
    var matchedTopic: String?
    var orderIndex: Int = 0
    var createdUTC: Date?

    var result: SearchResult?

    init(quote: SelectedQuote, orderIndex: Int) {
        self.id = quote.id
        self.kindRaw = quote.kind.rawValue
        self.itemID = quote.itemID
        self.author = quote.author
        self.body = quote.body
        self.permalink = quote.permalink
        self.score = quote.score
        self.rationale = quote.rationale
        self.matchedTopic = quote.matchedTopic
        self.orderIndex = orderIndex
        self.createdUTC = quote.createdUTC
    }

    var asValue: SelectedQuote {
        SelectedQuote(
            id: id,
            kind: SelectedQuote.Kind(rawValue: kindRaw) ?? .comment,
            itemID: itemID,
            author: author,
            body: body,
            permalink: permalink,
            score: score,
            rationale: rationale,
            matchedTopic: matchedTopic,
            createdUTC: createdUTC
        )
    }
}
