import Foundation
import SwiftUI

@MainActor
final class ProblemStageViewModel: ObservableObject {
    @Published var draft: ProblemDraft = .empty
    @Published var turns: [ConversationTurn] = []
    @Published var isBusy: Bool = false
    @Published var approvedAt: Date?
    @Published var errorText: String?
    @Published var pendingMessage: String?

    let projectID: UUID
    private let container: AppContainer

    init(projectID: UUID, container: AppContainer) {
        self.projectID = projectID
        self.container = container
    }

    var isApproved: Bool { approvedAt != nil }

    func load() async {
        AppLog.ui.info("ProblemStageVM.load() — projectID=\(self.projectID.uuidString, privacy: .public)")
        do {
            if let p = try await container.projectService.loadProject(id: projectID) {
                draft = p.problem?.draft ?? .empty
                approvedAt = p.problem?.approvedAt
                AppLog.ui.info("ProblemStageVM.load() loaded — draft.isEmpty=\(self.draft.isEmpty, privacy: .public) approvedAt=\(p.problem?.approvedAt?.description ?? "nil", privacy: .public)")
            }
            turns = try await container.repository.loadConversation(projectID: projectID, stage: .problem)
            if draft.isEmpty && turns.isEmpty {
                AppLog.ui.info("ProblemStageVM.load() — empty → initial generation")
                try await generateInitial()
            }
        } catch {
            AppLog.ui.error("ProblemStageVM.load() failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    func generateInitial() async throws {
        isBusy = true
        defer { isBusy = false }
        let result = try await container.conversationService.initializeProblemStage(projectID: projectID)
        draft = result.draft
        turns = try await container.repository.loadConversation(projectID: projectID, stage: .problem)
    }

    func send(_ message: String) async {
        pendingMessage = message
        isBusy = true
        defer {
            isBusy = false
            pendingMessage = nil
        }
        do {
            let result = try await container.conversationService.refineProblem(
                projectID: projectID, userMessage: message)
            draft = result.draft
            turns = try await container.repository.loadConversation(projectID: projectID, stage: .problem)
        } catch {
            AppLog.ui.error("ProblemStageVM.send failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    func approve() async {
        do {
            try await container.conversationService.approveProblem(projectID: projectID)
            if let p = try await container.projectService.loadProject(id: projectID) {
                approvedAt = p.problem?.approvedAt
            }
        } catch {
            AppLog.ui.error("ProblemStageVM.approve failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    func unapprove() async {
        do {
            try await container.conversationService.unapproveProblem(projectID: projectID)
            approvedAt = nil
        } catch {
            AppLog.ui.error("ProblemStageVM.unapprove failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    /// Re-run the Problem stage from scratch: drops approval, wipes the chat
    /// history, clears the local draft, and triggers a fresh initial
    /// generation. Used by the ApprovalBanner's Re-run button.
    func regenerate() async {
        isBusy = true
        errorText = nil
        defer { isBusy = false }
        do {
            try await container.conversationService.unapproveProblem(projectID: projectID)
            approvedAt = nil
            try await container.repository.clearConversation(projectID: projectID, stage: .problem)
            turns = []
            draft = .empty
            try await generateInitial()
        } catch {
            AppLog.ui.error("ProblemStageVM.regenerate failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }
}
