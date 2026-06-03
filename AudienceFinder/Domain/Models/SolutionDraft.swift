import Foundation

/// Value-type analogue of the persisted SolutionDefinition entity.
/// Three sections per spec §7: what the product is, how it solves the problem,
/// what differentiates it from alternatives.
struct SolutionDraft: Codable, Equatable, Sendable {
    var what: String
    var howItSolves: String
    var differentiation: String

    static let empty = SolutionDraft(what: "", howItSolves: "", differentiation: "")

    var isEmpty: Bool {
        what.isEmpty && howItSolves.isEmpty && differentiation.isEmpty
    }
}
