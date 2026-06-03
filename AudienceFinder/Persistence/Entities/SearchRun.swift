import Foundation
import SwiftData

@Model
final class SearchRun {
    @Attribute(.unique) var id: UUID = UUID()
    var ranAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \SearchResult.run) var results: [SearchResult] = []
    var project: Project?

    init(id: UUID = UUID(), ranAt: Date = Date()) {
        self.id = id
        self.ranAt = ranAt
    }
}
