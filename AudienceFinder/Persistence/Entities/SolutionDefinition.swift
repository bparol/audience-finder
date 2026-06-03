import Foundation
import SwiftData

@Model
final class SolutionDefinition {
    @Attribute(.unique) var id: UUID = UUID()
    var what: String = ""
    var howItSolves: String = ""
    var differentiation: String = ""
    var approvedAt: Date?

    var project: Project?

    init(draft: SolutionDraft = .empty) {
        self.id = UUID()
        self.what = draft.what
        self.howItSolves = draft.howItSolves
        self.differentiation = draft.differentiation
    }

    var draft: SolutionDraft {
        get { SolutionDraft(what: what, howItSolves: howItSolves, differentiation: differentiation) }
        set {
            what = newValue.what
            howItSolves = newValue.howItSolves
            differentiation = newValue.differentiation
        }
    }
}
