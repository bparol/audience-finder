import Foundation
import SwiftData

@Model
final class ProblemDefinition {
    @Attribute(.unique) var id: UUID = UUID()
    var what: String = ""
    var who: String = ""
    var manifests: String = ""
    var alternatives: String = ""
    var approvedAt: Date?

    var project: Project?

    init(draft: ProblemDraft = .empty) {
        self.id = UUID()
        self.what = draft.what
        self.who = draft.who
        self.manifests = draft.manifests
        self.alternatives = draft.alternatives
    }

    var draft: ProblemDraft {
        get { ProblemDraft(what: what, who: who, manifests: manifests, alternatives: alternatives) }
        set {
            what = newValue.what
            who = newValue.who
            manifests = newValue.manifests
            alternatives = newValue.alternatives
        }
    }
}
