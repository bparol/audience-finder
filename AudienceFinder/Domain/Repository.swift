import Foundation

/// Single persistence contract. The UI and services only call this — never SwiftData directly.
/// Plan 1 surface: enough to create projects, attach materials, persist Problem drafts and
/// conversation history.
protocol Repository: Sendable {
    // Projects
    func listProjects() async throws -> [ProjectRecord]
    func loadProject(id: UUID) async throws -> ProjectRecord?
    func createProject(name: String, description: String?) async throws -> ProjectRecord
    func updateProjectName(id: UUID, name: String) async throws
    func updateQuoteSelectionStrictness(projectID: UUID, value: String) async throws
    func deleteProject(id: UUID) async throws

    // Materials
    func attachMaterial(projectID: UUID,
                       name: String,
                       sourcePath: String?,
                       sourceDirectory: String?,
                       content: String,
                       contentType: ContentType,
                       byteSize: Int) async throws

    // Problem
    func saveProblemDraft(projectID: UUID, draft: ProblemDraft) async throws
    func approveProblem(projectID: UUID, at: Date) async throws
    /// Rolls back a previously approved Problem so the user can keep editing it.
    /// Clears `approvedAt` and walks `project.stage` back to `.problem`. Plan 2 will
    /// extend this to also invalidate downstream Solution/Topics drafts; in Plan 1
    /// there are no downstream stages yet, so this is a clean un-approve.
    func unapproveProblem(projectID: UUID) async throws

    // Solution
    func saveSolutionDraft(projectID: UUID, draft: SolutionDraft) async throws
    func approveSolution(projectID: UUID, at: Date) async throws
    func unapproveSolution(projectID: UUID) async throws

    // Topics
    func saveTopics(projectID: UUID, draft: TopicsDraft) async throws
    func approveTopics(projectID: UUID, at: Date) async throws
    func unapproveTopics(projectID: UUID) async throws

    // Search
    func persistSearchRun(projectID: UUID, run: SearchRunRecord) async throws
    func clearSearchRun(projectID: UUID) async throws
    /// Loads the project's search history split into the newest run (`current`)
    /// and every other unique past result (`past`), deduped by postID/permalink
    /// so the same Reddit post never appears twice. See spec
    /// `docs/superpowers/specs/2026-05-26-search-past-results-design.md` §6.
    func loadSearchHistory(projectID: UUID) async throws -> SearchHistoryRecord

    // Conversation
    func appendChatMessage(projectID: UUID,
                          stage: Stage,
                          role: ChatRole,
                          content: String,
                          producedDraftSnapshot: String?) async throws
    func loadConversation(projectID: UUID, stage: Stage) async throws -> [ConversationTurn]
    /// Delete all chat messages for a project's stage. Used when the user
    /// chooses to re-run the stage from scratch — wipes prior assistant
    /// turns so the new initial generation doesn't duplicate them.
    func clearConversation(projectID: UUID, stage: Stage) async throws
}

/// Snapshot of a Project + its Plan 1 relationships, fully decoupled from SwiftData.
struct ProjectRecord: Identifiable, Sendable, Equatable {
    let id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var stage: Stage
    var inputDescription: String?
    var materials: [MaterialRecord]
    var problem: ProblemRecord?
    var problemApprovedAt: Date?
    var solution: SolutionRecord?
    var solutionApprovedAt: Date?
    var topics: TopicsRecord?
    var topicsApprovedAt: Date?
    var latestSearch: SearchRunRecord?
    var llmProviderId: String
    var llmModelId: String
    /// Per-project strictness for the QuoteSelection LLM filter. Stored on
    /// `ProviderConfig`. Defaults to `"balanced"` when absent so legacy
    /// projects continue to behave as they did before this knob existed.
    var quoteSelectionStrictness: String
}

struct MaterialRecord: Identifiable, Sendable, Equatable {
    let id: UUID
    let name: String
    let sourcePath: String?
    let sourceDirectory: String?
    let content: String
    let contentType: ContentType
    let byteSize: Int
    let ingestedAt: Date
}

struct ProblemRecord: Sendable, Equatable {
    let id: UUID
    var draft: ProblemDraft
    var approvedAt: Date?
}

struct SolutionRecord: Sendable, Equatable {
    let id: UUID
    var draft: SolutionDraft
    var approvedAt: Date?
}

struct TopicsRecord: Sendable, Equatable {
    let id: UUID
    var draft: TopicsDraft
    var approvedAt: Date?
}

struct SearchRunRecord: Sendable, Equatable, Identifiable {
    let id: UUID
    var ranAt: Date
    var results: [SearchResultRecord]
}

/// Snapshot of a project's search history split into:
///   - `current`: the newest run (nil if the user has never searched)
///   - `past`: every unique past `SearchResultRecord` that doesn't reappear in
///             current. Deduped by postID (with permalink as a secondary key)
///             across all older runs — newest occurrence wins.
struct SearchHistoryRecord: Sendable, Equatable {
    let current: SearchRunRecord?
    let past: [SearchResultRecord]
}

struct SearchResultRecord: Codable, Sendable, Equatable, Identifiable {
    let id: UUID
    var platform: SearchPlatform
    var postID: String
    var sourceLabel: String
    var title: String
    var permalink: String
    var score: Int
    var numComments: Int
    var postBody: String
    var postAuthor: String?
    var postCreatedUTC: Date?
    var matchedTopic: String?
    var quotes: [SelectedQuote]

    var url: URL? { PermalinkURL.absolute(platform: platform, permalink: permalink).flatMap(URL.init(string:)) }
}

extension SearchResultRecord {
    /// Human-readable badge text for a search result, e.g. "r/loseit" or "Ask HN".
    var displaySourceLabel: String {
        switch platform {
        case .reddit:
            return "r/\(sourceLabel)"
        case .hackerNews:
            switch sourceLabel {
            case "ask_hn":  return "Ask HN"
            case "show_hn": return "Show HN"
            case "poll":    return "HN Poll"
            case "comment": return "HN Comment"
            default:        return "Hacker News"
            }
        }
    }
}
