import Foundation

/// Structured response we force the LLM into for the conversational refinement loop.
struct LLMRefinementResponse: Codable, Equatable, Sendable {
    let assistantMessage: String
    let updatedDraft: ProblemDraft?
    let proposedToApprove: Bool
}

struct ConversationStepResult: Sendable {
    let draft: ProblemDraft
    let assistantMessage: String
    let proposedToApprove: Bool
}

/// Structured response for the Solution refinement loop.
struct SolutionRefinementResponse: Codable, Equatable, Sendable {
    let assistantMessage: String
    let updatedDraft: SolutionDraft?
    let proposedToApprove: Bool
}

struct SolutionStepResult: Sendable {
    let draft: SolutionDraft
    let assistantMessage: String
    let proposedToApprove: Bool
}

/// Wire-format phrase from the LLM. No id (client assigns fresh UUIDs).
struct TopicsWirePhrase: Codable, Equatable, Sendable {
    let phrase: String
    let rationale: String
}

struct TopicsWireDraft: Codable, Equatable, Sendable {
    let phrases: [TopicsWirePhrase]

    func intoDomain() -> TopicsDraft {
        TopicsDraft(phrases: phrases.map { wire in
            TopicPhrase(phrase: wire.phrase, rationale: wire.rationale)
        })
    }
}

struct TopicsRefinementResponse: Codable, Equatable, Sendable {
    let assistantMessage: String
    let updatedDraft: TopicsWireDraft?
    let proposedToApprove: Bool
}

struct TopicsStepResult: Sendable {
    let draft: TopicsDraft
    let assistantMessage: String
    let proposedToApprove: Bool
}

/// Orchestrates Plan 1's Problem-stage conversational refinement loop.
/// Future stages (Solution, Topics) will be added in Plan 2 — the public API will mirror this.
actor ConversationService {
    private let repository: Repository
    private let llmRegistry: LLMProviderRegistry
    private let prompts: PromptLibrary
    private let decoder: JSONDecoder

    init(repository: Repository,
         llmRegistry: LLMProviderRegistry,
         prompts: PromptLibrary,
         decoder: JSONDecoder = JSONDecoder()) {
        self.repository = repository
        self.llmRegistry = llmRegistry
        self.prompts = prompts
        self.decoder = decoder
    }

    /// First-pass generation of the Problem draft from description + materials.
    /// No user-typed message yet — the LLM produces an opening draft + assistant greeting.
    func initializeProblemStage(projectID: UUID) async throws -> ConversationStepResult {
        AppLog.services.info("CS.initializeProblemStage(\(projectID.uuidString, privacy: .public))")
        let project = try await loadProjectOrThrow(projectID)
        AppLog.services.info("CS.init: project '\(project.name, privacy: .public)' materials=\(project.materials.count, privacy: .public)")
        let llm = try await resolveLLM(for: project)
        AppLog.services.info("CS.init: resolved LLM \(project.llmProviderId, privacy: .public) / \(project.llmModelId, privacy: .public)")
        let system = try prompts.systemPrompt(for: .problem)

        let userContext = Self.composeInitialContext(project: project)
        AppLog.services.info("CS.init: composed context — \(userContext.count, privacy: .public) chars, calling LLM…")
        let messages = [LLMMessage(role: .user, content: userContext)]
        let options = LLMOptions(model: project.llmModelId,
                                  maxTokens: 4096,
                                  temperature: 0.4,
                                  jsonSchema: nil,
                                  systemPrompt: system)

        let response = try await llm.chat(messages, options: options)
        AppLog.services.info("CS.init: LLM returned — content len=\(response.content.count, privacy: .public) stop=\(response.stopReason ?? "nil", privacy: .public)")
        let parsed = try parseRefinement(response.content)
        let draft = parsed.updatedDraft ?? .empty
        AppLog.services.info("CS.init: parsed — draft.isEmpty=\(draft.isEmpty, privacy: .public)")

        try await repository.saveProblemDraft(projectID: projectID, draft: draft)
        try await repository.appendChatMessage(
            projectID: projectID,
            stage: .problem,
            role: .assistant,
            content: parsed.assistantMessage,
            producedDraftSnapshot: try? encodeDraft(draft)
        )

        return ConversationStepResult(draft: draft,
                                       assistantMessage: parsed.assistantMessage,
                                       proposedToApprove: parsed.proposedToApprove)
    }

    /// User typed a refinement message — append to history, ask LLM for an updated draft + reply.
    func refineProblem(projectID: UUID, userMessage: String) async throws -> ConversationStepResult {
        let project = try await loadProjectOrThrow(projectID)
        let llm = try await resolveLLM(for: project)
        let system = try prompts.systemPrompt(for: .problem)

        // Record the user turn first so a subsequent re-load includes it.
        try await repository.appendChatMessage(
            projectID: projectID,
            stage: .problem,
            role: .user,
            content: userMessage,
            producedDraftSnapshot: nil
        )

        let history = try await repository.loadConversation(projectID: projectID, stage: .problem)
        let initialContext = LLMMessage(role: .user,
                                         content: Self.composeInitialContext(project: project))
        var messages: [LLMMessage] = [initialContext]
        messages.append(contentsOf: history.map {
            LLMMessage(role: $0.role, content: $0.content)
        })

        let options = LLMOptions(model: project.llmModelId,
                                  maxTokens: 4096,
                                  temperature: 0.4,
                                  jsonSchema: nil,
                                  systemPrompt: system)

        let response = try await llm.chat(messages, options: options)
        let parsed = try parseRefinement(response.content)
        let newDraft = parsed.updatedDraft ?? project.problem?.draft ?? .empty

        try await repository.saveProblemDraft(projectID: projectID, draft: newDraft)
        try await repository.appendChatMessage(
            projectID: projectID,
            stage: .problem,
            role: .assistant,
            content: parsed.assistantMessage,
            producedDraftSnapshot: try? encodeDraft(newDraft)
        )

        return ConversationStepResult(draft: newDraft,
                                       assistantMessage: parsed.assistantMessage,
                                       proposedToApprove: parsed.proposedToApprove)
    }

    /// User clicked Approve.
    func approveProblem(projectID: UUID) async throws {
        AppLog.services.info("CS.approveProblem(\(projectID.uuidString, privacy: .public))")
        try await repository.approveProblem(projectID: projectID, at: Date())
    }

    /// User clicked Edit on the approval banner — roll back to editable Problem.
    func unapproveProblem(projectID: UUID) async throws {
        AppLog.services.info("CS.unapproveProblem(\(projectID.uuidString, privacy: .public))")
        try await repository.unapproveProblem(projectID: projectID)
    }

    // MARK: - Solution

    func initializeSolutionStage(projectID: UUID) async throws -> SolutionStepResult {
        AppLog.services.info("CS.initializeSolutionStage(\(projectID.uuidString, privacy: .public))")
        let project = try await loadProjectOrThrow(projectID)
        let llm = try await resolveLLM(for: project)
        let system = try prompts.systemPrompt(for: .solution)

        let userContext = Self.composeSolutionContext(project: project)
        let messages = [LLMMessage(role: .user, content: userContext)]
        let options = LLMOptions(model: project.llmModelId,
                                  maxTokens: 4096,
                                  temperature: 0.4,
                                  jsonSchema: nil,
                                  systemPrompt: system)

        let response = try await llm.chat(messages, options: options)
        let parsed = try parseSolutionRefinement(response.content)
        let draft = parsed.updatedDraft ?? .empty

        try await repository.saveSolutionDraft(projectID: projectID, draft: draft)
        try await repository.appendChatMessage(
            projectID: projectID,
            stage: .solution,
            role: .assistant,
            content: parsed.assistantMessage,
            producedDraftSnapshot: try? encodeSolutionDraft(draft)
        )

        return SolutionStepResult(draft: draft,
                                   assistantMessage: parsed.assistantMessage,
                                   proposedToApprove: parsed.proposedToApprove)
    }

    func refineSolution(projectID: UUID, userMessage: String) async throws -> SolutionStepResult {
        AppLog.services.info("CS.refineSolution(\(projectID.uuidString, privacy: .public))")
        let project = try await loadProjectOrThrow(projectID)
        let llm = try await resolveLLM(for: project)
        let system = try prompts.systemPrompt(for: .solution)

        try await repository.appendChatMessage(
            projectID: projectID, stage: .solution,
            role: .user, content: userMessage, producedDraftSnapshot: nil)

        let history = try await repository.loadConversation(projectID: projectID, stage: .solution)
        let initialContext = LLMMessage(role: .user,
                                         content: Self.composeSolutionContext(project: project))
        var messages: [LLMMessage] = [initialContext]
        messages.append(contentsOf: history.map {
            LLMMessage(role: $0.role, content: $0.content)
        })

        let options = LLMOptions(model: project.llmModelId,
                                  maxTokens: 4096,
                                  temperature: 0.4,
                                  jsonSchema: nil,
                                  systemPrompt: system)

        let response = try await llm.chat(messages, options: options)
        let parsed = try parseSolutionRefinement(response.content)
        let newDraft = parsed.updatedDraft ?? project.solution?.draft ?? .empty

        try await repository.saveSolutionDraft(projectID: projectID, draft: newDraft)
        try await repository.appendChatMessage(
            projectID: projectID, stage: .solution,
            role: .assistant, content: parsed.assistantMessage,
            producedDraftSnapshot: try? encodeSolutionDraft(newDraft))

        return SolutionStepResult(draft: newDraft,
                                   assistantMessage: parsed.assistantMessage,
                                   proposedToApprove: parsed.proposedToApprove)
    }

    func approveSolution(projectID: UUID) async throws {
        AppLog.services.info("CS.approveSolution(\(projectID.uuidString, privacy: .public))")
        try await repository.approveSolution(projectID: projectID, at: Date())
    }

    func unapproveSolution(projectID: UUID) async throws {
        AppLog.services.info("CS.unapproveSolution(\(projectID.uuidString, privacy: .public))")
        try await repository.unapproveSolution(projectID: projectID)
    }

    private func parseSolutionRefinement(_ text: String) throws -> SolutionRefinementResponse {
        let cleaned = JSONExtractor.extract(from: text)
        guard let data = cleaned.data(using: .utf8) else {
            throw ProviderError.decoding(detail: "could not encode LLM content as UTF-8")
        }
        do {
            return try decoder.decode(SolutionRefinementResponse.self, from: data)
        } catch {
            AppLog.services.error("Solution: decode failed — raw (first 2000 chars): \(text.prefix(2000), privacy: .public)")
            throw ProviderError.decoding(detail: "solution refinement JSON: \(error.localizedDescription)")
        }
    }

    private func encodeSolutionDraft(_ draft: SolutionDraft) throws -> String {
        let data = try JSONEncoder().encode(draft)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func composeSolutionContext(project: ProjectRecord) -> String {
        var parts: [String] = []
        parts.append("=== Approved Problem ===")
        if let problem = project.problem {
            let p = problem.draft
            parts.append("What is the problem?\n\(p.what)")
            parts.append("Who has it?\n\(p.who)")
            parts.append("How does it manifest?\n\(p.manifests)")
            parts.append("What have they tried?\n\(p.alternatives)")
        } else {
            parts.append("(no Problem found — should not happen, Solution stage requires approved Problem)")
        }

        parts.append("")
        parts.append("=== Product description ===")
        parts.append(project.inputDescription?.isEmpty == false
                      ? project.inputDescription!
                      : "(none provided)")

        parts.append("")
        parts.append("=== Materials (\(project.materials.count) files) ===")
        for m in project.materials {
            if !m.contentType.llmHeader.isEmpty {
                parts.append("")
                parts.append(m.contentType.llmHeader + " (" + m.name + ")")
            } else {
                parts.append("")
                parts.append("--- " + m.name + " ---")
            }
            parts.append(m.content)
        }
        return parts.joined(separator: "\n")
    }

    // MARK: - Topics

    func initializeTopicsStage(projectID: UUID) async throws -> TopicsStepResult {
        AppLog.services.info("CS.initializeTopicsStage(\(projectID.uuidString, privacy: .public))")
        let project = try await loadProjectOrThrow(projectID)
        let llm = try await resolveLLM(for: project)
        let system = try prompts.systemPrompt(for: .topics)

        let userContext = Self.composeTopicsContext(project: project)
        let messages = [LLMMessage(role: .user, content: userContext)]
        let options = LLMOptions(model: project.llmModelId,
                                  maxTokens: 4096,
                                  temperature: 0.4,
                                  jsonSchema: nil,
                                  systemPrompt: system)

        let response = try await llm.chat(messages, options: options)
        let parsed = try parseTopicsRefinement(response.content)
        let draft = parsed.updatedDraft?.intoDomain() ?? .empty

        try await repository.saveTopics(projectID: projectID, draft: draft)
        try await repository.appendChatMessage(
            projectID: projectID,
            stage: .topics,
            role: .assistant,
            content: parsed.assistantMessage,
            producedDraftSnapshot: try? encodeTopicsDraft(draft)
        )

        return TopicsStepResult(draft: draft,
                                 assistantMessage: parsed.assistantMessage,
                                 proposedToApprove: parsed.proposedToApprove)
    }

    func refineTopics(projectID: UUID, userMessage: String) async throws -> TopicsStepResult {
        AppLog.services.info("CS.refineTopics(\(projectID.uuidString, privacy: .public))")
        let project = try await loadProjectOrThrow(projectID)
        let llm = try await resolveLLM(for: project)
        let system = try prompts.systemPrompt(for: .topics)

        try await repository.appendChatMessage(
            projectID: projectID, stage: .topics,
            role: .user, content: userMessage, producedDraftSnapshot: nil)

        let history = try await repository.loadConversation(projectID: projectID, stage: .topics)
        let initialContext = LLMMessage(role: .user,
                                         content: Self.composeTopicsContext(project: project))
        var messages: [LLMMessage] = [initialContext]
        messages.append(contentsOf: history.map {
            LLMMessage(role: $0.role, content: $0.content)
        })

        let options = LLMOptions(model: project.llmModelId,
                                  maxTokens: 4096,
                                  temperature: 0.4,
                                  jsonSchema: nil,
                                  systemPrompt: system)

        let response = try await llm.chat(messages, options: options)
        let parsed = try parseTopicsRefinement(response.content)
        let newDraft = parsed.updatedDraft?.intoDomain() ?? project.topics?.draft ?? .empty

        try await repository.saveTopics(projectID: projectID, draft: newDraft)
        try await repository.appendChatMessage(
            projectID: projectID, stage: .topics,
            role: .assistant, content: parsed.assistantMessage,
            producedDraftSnapshot: try? encodeTopicsDraft(newDraft))

        return TopicsStepResult(draft: newDraft,
                                 assistantMessage: parsed.assistantMessage,
                                 proposedToApprove: parsed.proposedToApprove)
    }

    func approveTopics(projectID: UUID) async throws {
        AppLog.services.info("CS.approveTopics(\(projectID.uuidString, privacy: .public))")
        try await repository.approveTopics(projectID: projectID, at: Date())
    }

    func unapproveTopics(projectID: UUID) async throws {
        AppLog.services.info("CS.unapproveTopics(\(projectID.uuidString, privacy: .public))")
        try await repository.unapproveTopics(projectID: projectID)
    }

    private func parseTopicsRefinement(_ text: String) throws -> TopicsRefinementResponse {
        let cleaned = JSONExtractor.extract(from: text)
        guard let data = cleaned.data(using: .utf8) else {
            throw ProviderError.decoding(detail: "could not encode LLM content as UTF-8")
        }
        do {
            return try decoder.decode(TopicsRefinementResponse.self, from: data)
        } catch {
            AppLog.services.error("Topics: decode failed — raw (first 2000 chars): \(text.prefix(2000), privacy: .public)")
            throw ProviderError.decoding(detail: "topics refinement JSON: \(error.localizedDescription)")
        }
    }

    private func encodeTopicsDraft(_ draft: TopicsDraft) throws -> String {
        let data = try JSONEncoder().encode(draft)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func composeTopicsContext(project: ProjectRecord) -> String {
        var parts: [String] = []
        parts.append("=== Approved Problem ===")
        if let problem = project.problem {
            let p = problem.draft
            parts.append("What is the problem?\n\(p.what)")
            parts.append("Who has it?\n\(p.who)")
            parts.append("How does it manifest?\n\(p.manifests)")
            parts.append("What have they tried?\n\(p.alternatives)")
        } else {
            parts.append("(no Problem found — should not happen, Topics stage requires approved Problem)")
        }

        parts.append("")
        parts.append("=== Approved Solution ===")
        if let solution = project.solution {
            let s = solution.draft
            parts.append("What is the product?\n\(s.what)")
            parts.append("How it solves the problem:\n\(s.howItSolves)")
            parts.append("Differentiation:\n\(s.differentiation)")
        } else {
            parts.append("(no Solution found — should not happen, Topics stage requires approved Solution)")
        }

        parts.append("")
        parts.append("=== Product description ===")
        parts.append(project.inputDescription?.isEmpty == false
                      ? project.inputDescription!
                      : "(none provided)")

        parts.append("")
        parts.append("=== Materials (\(project.materials.count) files) ===")
        for m in project.materials {
            if !m.contentType.llmHeader.isEmpty {
                parts.append("")
                parts.append(m.contentType.llmHeader + " (" + m.name + ")")
            } else {
                parts.append("")
                parts.append("--- " + m.name + " ---")
            }
            parts.append(m.content)
        }
        return parts.joined(separator: "\n")
    }

    // MARK: - Internals

    private func loadProjectOrThrow(_ id: UUID) async throws -> ProjectRecord {
        guard let p = try await repository.loadProject(id: id) else {
            throw RepositoryError.projectNotFound(id)
        }
        return p
    }

    private func resolveLLM(for project: ProjectRecord) async throws -> any LLMProvider {
        guard let providerID = LLMProviderID(rawValue: project.llmProviderId) else {
            throw ProviderError.unsupported(detail: "unknown LLM provider id \(project.llmProviderId)")
        }
        return try await llmRegistry.providerOrThrow(for: providerID)
    }

    private func parseRefinement(_ text: String) throws -> LLMRefinementResponse {
        let cleaned = JSONExtractor.extract(from: text)
        guard let data = cleaned.data(using: .utf8) else {
            throw ProviderError.decoding(detail: "could not encode LLM content as UTF-8")
        }
        do {
            return try decoder.decode(LLMRefinementResponse.self, from: data)
        } catch {
            AppLog.services.error("Problem: decode failed — raw (first 2000 chars): \(text.prefix(2000), privacy: .public)")
            throw ProviderError.decoding(detail: "refinement JSON: \(error.localizedDescription)")
        }
    }

    private func encodeDraft(_ draft: ProblemDraft) throws -> String {
        let data = try JSONEncoder().encode(draft)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func composeInitialContext(project: ProjectRecord) -> String {
        var parts: [String] = []
        parts.append("=== Product description ===")
        parts.append(project.inputDescription?.isEmpty == false
                      ? project.inputDescription!
                      : "(none provided)")
        parts.append("")
        parts.append("=== Materials (\(project.materials.count) files) ===")
        for m in project.materials {
            if !m.contentType.llmHeader.isEmpty {
                parts.append("")
                parts.append(m.contentType.llmHeader + " (" + m.name + ")")
            } else {
                parts.append("")
                parts.append("--- " + m.name + " ---")
            }
            parts.append(m.content)
        }
        return parts.joined(separator: "\n")
    }
}
