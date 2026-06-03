import Foundation

/// A single search phrase row in the Topics list. Platform-agnostic — the
/// per-platform search adapter (Reddit today; others later) decides how to
/// scope the query when it runs Discovery.
struct TopicPhrase: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    var phrase: String
    var rationale: String
    var isCustom: Bool

    init(id: UUID = UUID(),
         phrase: String,
         rationale: String = "",
         isCustom: Bool = false) {
        self.id = id
        self.phrase = phrase
        self.rationale = rationale
        self.isCustom = isCustom
    }
}
