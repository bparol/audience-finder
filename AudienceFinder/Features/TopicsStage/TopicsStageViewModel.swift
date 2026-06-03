import Foundation
import SwiftUI

@MainActor
final class TopicsStageViewModel: ObservableObject {
    @Published var draft: TopicsDraft = .empty
    @Published var turns: [ConversationTurn] = []
    @Published var isBusy: Bool = false
    @Published var approvedAt: Date?
    @Published var errorText: String?
    @Published var pendingMessage: String?
    /// How many quotes from the latest search were attributed to each topic
    /// phrase, by `matchedTopic`. Empty until a search has run.
    @Published var quoteCountByTopic: [String: Int] = [:]
    @Published var latestSearchRanAt: Date?

    let projectID: UUID
    private let container: AppContainer

    init(projectID: UUID, container: AppContainer) {
        self.projectID = projectID
        self.container = container
    }

    var isApproved: Bool { approvedAt != nil }

    func load() async {
        AppLog.ui.info("TopicsStageVM.load() — projectID=\(self.projectID.uuidString, privacy: .public)")
        do {
            if let p = try await container.projectService.loadProject(id: projectID) {
                draft = p.topics?.draft ?? .empty
                approvedAt = p.topics?.approvedAt
                refreshQuoteCounts(from: p)
                AppLog.ui.info("TopicsStageVM.load() loaded — phrases=\(self.draft.phrases.count, privacy: .public) approvedAt=\(p.topics?.approvedAt?.description ?? "nil", privacy: .public)")
            }
            turns = try await container.repository.loadConversation(projectID: projectID, stage: .topics)
            if draft.isEmpty && turns.isEmpty {
                AppLog.ui.info("TopicsStageVM.load() — empty → initial generation")
                try await generateInitial()
            }
        } catch {
            AppLog.ui.error("TopicsStageVM.load() failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    /// Walks the latest persisted search run and tallies how many quotes each
    /// topic phrase contributed. Empty dict if no run exists yet.
    private func refreshQuoteCounts(from project: ProjectRecord) {
        guard let run = project.latestSearch else {
            quoteCountByTopic = [:]
            latestSearchRanAt = nil
            return
        }
        var counts: [String: Int] = [:]
        for result in run.results {
            for quote in result.quotes {
                if let topic = quote.matchedTopic {
                    counts[topic, default: 0] += 1
                }
            }
        }
        quoteCountByTopic = counts
        latestSearchRanAt = run.ranAt
    }

    func generateInitial() async throws {
        isBusy = true
        defer { isBusy = false }
        let result = try await container.conversationService.initializeTopicsStage(projectID: projectID)
        draft = result.draft
        turns = try await container.repository.loadConversation(projectID: projectID, stage: .topics)
    }

    func send(_ message: String) async {
        pendingMessage = message
        isBusy = true
        defer {
            isBusy = false
            pendingMessage = nil
        }
        do {
            let result = try await container.conversationService.refineTopics(
                projectID: projectID, userMessage: message)
            draft = result.draft
            turns = try await container.repository.loadConversation(projectID: projectID, stage: .topics)
        } catch {
            AppLog.ui.error("TopicsStageVM.send failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    func approve() async {
        do {
            try await container.conversationService.approveTopics(projectID: projectID)
            if let p = try await container.projectService.loadProject(id: projectID) {
                approvedAt = p.topics?.approvedAt
            }
        } catch {
            AppLog.ui.error("TopicsStageVM.approve failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    func unapprove() async {
        do {
            try await container.conversationService.unapproveTopics(projectID: projectID)
            approvedAt = nil
        } catch {
            AppLog.ui.error("TopicsStageVM.unapprove failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    /// Re-run the Topics stage from scratch. See ProblemStageViewModel.regenerate.
    func regenerate() async {
        isBusy = true
        errorText = nil
        defer { isBusy = false }
        do {
            try await container.conversationService.unapproveTopics(projectID: projectID)
            approvedAt = nil
            try await container.repository.clearConversation(projectID: projectID, stage: .topics)
            turns = []
            draft = .empty
            try await generateInitial()
        } catch {
            AppLog.ui.error("TopicsStageVM.regenerate failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    /// Adds a user-typed phrase to the end of the list and persists.
    func addPhrase(_ text: String, rationale: String = "Manually added") async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let newPhrase = TopicPhrase(phrase: trimmed, rationale: rationale, isCustom: true)
        var updated = draft
        updated.phrases.append(newPhrase)
        do {
            try await container.repository.saveTopics(projectID: projectID, draft: updated)
            draft = updated
        } catch {
            AppLog.ui.error("TopicsStageVM.addPhrase failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }

    func removePhrase(id: UUID) async {
        var updated = draft
        updated.phrases.removeAll(where: { $0.id == id })
        guard updated != draft else { return }
        do {
            try await container.repository.saveTopics(projectID: projectID, draft: updated)
            draft = updated
        } catch {
            AppLog.ui.error("TopicsStageVM.removePhrase failed: \(error.localizedDescription, privacy: .public)")
            errorText = error.localizedDescription
        }
    }
}
