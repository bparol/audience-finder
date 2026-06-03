import Foundation

/// Value-type analogue of the persisted ProblemDefinition entity.
/// The UI and services pass this around so SwiftData types never leak above the persistence layer.
struct ProblemDraft: Codable, Equatable, Sendable {
    var what: String
    var who: String
    var manifests: String
    var alternatives: String

    static let empty = ProblemDraft(what: "", who: "", manifests: "", alternatives: "")

    var isEmpty: Bool {
        what.isEmpty && who.isEmpty && manifests.isEmpty && alternatives.isEmpty
    }
}
