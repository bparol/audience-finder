import Foundation
import SwiftUI

@MainActor
final class SolutionStageViewModel: ObservableObject {
    @Published var draft: SolutionDraft = .empty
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
        AppLog.ui.info("SolutionStageVM.load() — projectID=\(self.projectID.uuidString, privacy: .public)")
        do {
            if let p = try await container.projectService.loadProject(id: projectID) {
                draft = p.solution?.draft ?? .empty
                approvedAt = p.solution?.approvedAt
                AppLog.ui.info("SolutionStageVM.load() loaded — draft.isEmpty=\(self.draft.isEmpty, privacy: .public) approvedAt=\(p.solution?.approvedAt?.description ?? "nil", privacy: .public)")
            }
            turns = try await container.repository.loadConversation(projectID: projectID, stage: .solution)
            if draft.isEmpty && turns.isEmpty {
                AppLog.ui.info("SolutionStageVM.load() — empty → initial generation")
                try await generateInitial()
            }
        } catch {
            AppLog.ui.error("SolutionStageVM.load() failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    func generateInitial() async throws {
        isBusy = true
        defer { isBusy = false }
        let result = try await container.conversationService.initializeSolutionStage(projectID: projectID)
        draft = result.draft
        turns = try await container.repository.loadConversation(projectID: projectID, stage: .solution)
    }

    func send(_ message: String) async {
        pendingMessage = message
        isBusy = true
        defer {
            isBusy = false
            pendingMessage = nil
        }
        do {
            let result = try await container.conversationService.refineSolution(
                projectID: projectID, userMessage: message)
            draft = result.draft
            turns = try await container.repository.loadConversation(projectID: projectID, stage: .solution)
        } catch {
            AppLog.ui.error("SolutionStageVM.send failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    func approve() async {
        do {
            try await container.conversationService.approveSolution(projectID: projectID)
            if let p = try await container.projectService.loadProject(id: projectID) {
                approvedAt = p.solution?.approvedAt
            }
        } catch {
            AppLog.ui.error("SolutionStageVM.approve failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    func unapprove() async {
        do {
            try await container.conversationService.unapproveSolution(projectID: projectID)
            approvedAt = nil
        } catch {
            AppLog.ui.error("SolutionStageVM.unapprove failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    /// Re-run the Solution stage from scratch. See ProblemStageViewModel.regenerate.
    func regenerate() async {
        isBusy = true
        errorText = nil
        defer { isBusy = false }
        do {
            try await container.conversationService.unapproveSolution(projectID: projectID)
            approvedAt = nil
            try await container.repository.clearConversation(projectID: projectID, stage: .solution)
            turns = []
            draft = .empty
            try await generateInitial()
        } catch {
            AppLog.ui.error("SolutionStageVM.regenerate failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }
}
