import Foundation
import SwiftData

actor LocalRepository: Repository {
    private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    // MARK: - Projects

    func listProjects() async throws -> [ProjectRecord] {
        try await perform { context in
            let descriptor = FetchDescriptor<Project>(sortBy: [SortDescriptor(\.createdAt)])
            let projects = try context.fetch(descriptor)
            return projects.map(Self.snapshot(of:))
        }
    }

    func loadProject(id: UUID) async throws -> ProjectRecord? {
        try await perform { context in
            try Self.find(projectID: id, in: context).map(Self.snapshot(of:))
        }
    }

    func createProject(name: String, description: String?) async throws -> ProjectRecord {
        try await perform { context in
            let project = Project(name: name, inputDescription: description)
            let config = ProviderConfig()
            project.providerConfig = config
            context.insert(project)
            try context.save()
            return Self.snapshot(of: project)
        }
    }

    func updateProjectName(id: UUID, name: String) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: id, in: context) else {
                throw RepositoryError.projectNotFound(id)
            }
            p.name = name
            p.updatedAt = Date()
            try context.save()
        }
    }

    func updateQuoteSelectionStrictness(projectID: UUID, value: String) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            // `ProviderConfig` is created alongside the project, but defend
            // against an older row that lost it for any reason.
            let cfg = p.providerConfig ?? {
                let new = ProviderConfig()
                p.providerConfig = new
                return new
            }()
            cfg.quoteSelectionStrictness = value
            p.updatedAt = Date()
            try context.save()
        }
    }

    func deleteProject(id: UUID) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: id, in: context) else {
                throw RepositoryError.projectNotFound(id)
            }
            context.delete(p)
            try context.save()
        }
    }

    // MARK: - Materials

    func attachMaterial(projectID: UUID,
                       name: String,
                       sourcePath: String?,
                       sourceDirectory: String?,
                       content: String,
                       contentType: ContentType,
                       byteSize: Int) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            let material = Material(name: name,
                                    sourcePath: sourcePath,
                                    sourceDirectory: sourceDirectory,
                                    content: content,
                                    contentType: contentType,
                                    byteSize: byteSize)
            material.project = p
            p.materials.append(material)
            p.updatedAt = Date()
            context.insert(material)
            try context.save()
        }
    }

    // MARK: - Problem

    func saveProblemDraft(projectID: UUID, draft: ProblemDraft) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            if let existing = p.problem {
                existing.draft = draft
            } else {
                let pd = ProblemDefinition(draft: draft)
                pd.project = p
                p.problem = pd
                context.insert(pd)
            }
            p.updatedAt = Date()
            try context.save()
        }
    }

    func approveProblem(projectID: UUID, at: Date) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            guard let problem = p.problem else {
                throw RepositoryError.persistenceFailure(detail: "no Problem to approve")
            }
            problem.approvedAt = at
            p.stage = .solution
            p.updatedAt = at
            try context.save()
        }
    }

    func unapproveProblem(projectID: UUID) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            // Clear approval on the Problem entity, walk project.stage back to .problem.
            // Plan 2 will additionally cascade-invalidate Solution/Topics here.
            p.problem?.approvedAt = nil
            p.stage = .problem
            p.updatedAt = Date()
            try context.save()
        }
    }

    // MARK: - Solution

    func saveSolutionDraft(projectID: UUID, draft: SolutionDraft) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            if let existing = p.solution {
                existing.draft = draft
            } else {
                let sd = SolutionDefinition(draft: draft)
                sd.project = p
                p.solution = sd
                context.insert(sd)
            }
            p.updatedAt = Date()
            try context.save()
        }
    }

    func approveSolution(projectID: UUID, at: Date) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            guard let solution = p.solution else {
                throw RepositoryError.persistenceFailure(detail: "no Solution to approve")
            }
            solution.approvedAt = at
            p.stage = .topics
            p.updatedAt = at
            try context.save()
        }
    }

    func unapproveSolution(projectID: UUID) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            p.solution?.approvedAt = nil
            p.stage = .solution
            p.updatedAt = Date()
            try context.save()
        }
    }

    // MARK: - Topics

    func saveTopics(projectID: UUID, draft: TopicsDraft) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            let list: TopicList
            if let existing = p.topicList {
                for existingRow in existing.phrases {
                    context.delete(existingRow)
                }
                existing.phrases = []
                list = existing
            } else {
                let new = TopicList()
                new.project = p
                p.topicList = new
                context.insert(new)
                list = new
            }
            for (idx, phrase) in draft.phrases.enumerated() {
                let row = SearchTopic(phrase: phrase, orderIndex: idx)
                row.topicList = list
                list.phrases.append(row)
                context.insert(row)
            }
            p.updatedAt = Date()
            try context.save()
        }
    }

    func approveTopics(projectID: UUID, at: Date) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            guard let list = p.topicList else {
                throw RepositoryError.persistenceFailure(detail: "no Topics to approve")
            }
            list.approvedAt = at
            p.stage = .search
            p.updatedAt = at
            try context.save()
        }
    }

    func unapproveTopics(projectID: UUID) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            p.topicList?.approvedAt = nil
            p.stage = .topics
            p.updatedAt = Date()
            try context.save()
        }
    }

    // MARK: - Search

    func persistSearchRun(projectID: UUID, run: SearchRunRecord) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            // Append, don't replace. Prior runs become the "Past Search Results"
            // section in the Search tab.
            let entity = SearchRun(id: run.id, ranAt: run.ranAt)
            entity.project = p
            p.searchRuns.append(entity)
            context.insert(entity)

            for (resultIdx, r) in run.results.enumerated() {
                let resultRow = SearchResult(
                    id: r.id,
                    postID: r.postID,
                    sourceLabel: r.sourceLabel,
                    title: r.title,
                    permalink: r.permalink,
                    score: r.score,
                    numComments: r.numComments,
                    postBody: r.postBody,
                    postAuthor: r.postAuthor,
                    postCreatedUTC: r.postCreatedUTC,
                    matchedTopic: r.matchedTopic,
                    orderIndex: resultIdx,
                    platform: r.platform
                )
                resultRow.run = entity
                entity.results.append(resultRow)
                context.insert(resultRow)

                for (quoteIdx, quote) in r.quotes.enumerated() {
                    let quoteRow = SelectedQuoteEntity(quote: quote, orderIndex: quoteIdx)
                    quoteRow.result = resultRow
                    resultRow.quotes.append(quoteRow)
                    context.insert(quoteRow)
                }
            }

            p.updatedAt = Date()
            try context.save()
        }
    }

    func clearSearchRun(projectID: UUID) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            guard !p.searchRuns.isEmpty else { return }
            for run in p.searchRuns {
                context.delete(run)
            }
            p.searchRuns = []
            p.updatedAt = Date()
            try context.save()
        }
    }

    func loadSearchHistory(projectID: UUID) async throws -> SearchHistoryRecord {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            let sortedRuns = p.searchRuns.sorted(by: { $0.ranAt > $1.ranAt })
            guard let newest = sortedRuns.first else {
                return SearchHistoryRecord(current: nil, past: [])
            }

            let current = Self.snapshot(of: newest)

            var excludedPostIDs = Set<String>()
            var excludedPermalinks = Set<String>()
            for r in current.results {
                excludedPostIDs.insert(r.postID)
                if !r.permalink.isEmpty {
                    excludedPermalinks.insert(r.permalink)
                }
            }

            var past: [SearchResultRecord] = []
            for olderRun in sortedRuns.dropFirst() {
                let sortedResults = olderRun.results.sorted(by: { $0.orderIndex < $1.orderIndex })
                for r in sortedResults {
                    if excludedPostIDs.contains(r.postID) { continue }
                    if !r.permalink.isEmpty, excludedPermalinks.contains(r.permalink) { continue }
                    past.append(Self.snapshot(of: r))
                    excludedPostIDs.insert(r.postID)
                    if !r.permalink.isEmpty {
                        excludedPermalinks.insert(r.permalink)
                    }
                }
            }

            return SearchHistoryRecord(current: current, past: past)
        }
    }

    // MARK: - Conversation

    func appendChatMessage(projectID: UUID,
                          stage: Stage,
                          role: ChatRole,
                          content: String,
                          producedDraftSnapshot: String?) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            let conversation = p.conversations.first(where: { $0.stage == stage })
                ?? {
                    let new = Conversation(stage: stage)
                    new.project = p
                    p.conversations.append(new)
                    context.insert(new)
                    return new
                }()
            let msg = ChatMessage(role: role,
                                  content: content,
                                  producedDraftSnapshot: producedDraftSnapshot)
            msg.conversation = conversation
            conversation.messages.append(msg)
            context.insert(msg)
            p.updatedAt = Date()
            try context.save()
        }
    }

    func loadConversation(projectID: UUID, stage: Stage) async throws -> [ConversationTurn] {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            guard let convo = p.conversations.first(where: { $0.stage == stage }) else {
                return []
            }
            return convo.messages
                .sorted(by: { $0.timestamp < $1.timestamp })
                .map { ConversationTurn(id: $0.id,
                                        role: $0.role,
                                        content: $0.content,
                                        timestamp: $0.timestamp) }
        }
    }

    func clearConversation(projectID: UUID, stage: Stage) async throws {
        try await perform { context in
            guard let p = try Self.find(projectID: projectID, in: context) else {
                throw RepositoryError.projectNotFound(projectID)
            }
            guard let convo = p.conversations.first(where: { $0.stage == stage }) else {
                return
            }
            for msg in convo.messages {
                context.delete(msg)
            }
            convo.messages = []
            p.updatedAt = Date()
            try context.save()
        }
    }

    // MARK: - Helpers

    private func perform<T>(_ operation: @Sendable (ModelContext) throws -> T) async throws -> T {
        let context = ModelContext(container)
        return try operation(context)
    }

    private static func find(projectID: UUID, in context: ModelContext) throws -> Project? {
        let descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == projectID })
        return try context.fetch(descriptor).first
    }

    static func snapshot(of run: SearchRun) -> SearchRunRecord {
        let sortedResults = run.results.sorted(by: { $0.orderIndex < $1.orderIndex })
        return SearchRunRecord(
            id: run.id,
            ranAt: run.ranAt,
            results: sortedResults.map(Self.snapshot(of:))
        )
    }

    static func snapshot(of r: SearchResult) -> SearchResultRecord {
        let sortedQuotes = r.quotes.sorted(by: { $0.orderIndex < $1.orderIndex })
        return SearchResultRecord(
            id: r.id,
            platform: r.platformValue,
            postID: r.postID,
            sourceLabel: r.sourceLabel,
            title: r.title,
            permalink: r.permalink,
            score: r.score,
            numComments: r.numComments,
            postBody: r.postBody,
            postAuthor: r.postAuthor,
            postCreatedUTC: r.postCreatedUTC,
            matchedTopic: r.matchedTopic,
            quotes: sortedQuotes.map(\.asValue)
        )
    }

    private static func snapshot(of p: Project) -> ProjectRecord {
        let materials: [MaterialRecord] = p.materials.map {
            MaterialRecord(id: $0.id,
                           name: $0.name,
                           sourcePath: $0.sourcePath,
                           sourceDirectory: $0.sourceDirectory,
                           content: $0.content,
                           contentType: $0.contentType,
                           byteSize: $0.byteSize,
                           ingestedAt: $0.ingestedAt)
        }
        let problem: ProblemRecord? = p.problem.map {
            ProblemRecord(id: $0.id, draft: $0.draft, approvedAt: $0.approvedAt)
        }
        let solution: SolutionRecord? = p.solution.map {
            SolutionRecord(id: $0.id, draft: $0.draft, approvedAt: $0.approvedAt)
        }
        let topics: TopicsRecord? = p.topicList.map {
            TopicsRecord(id: $0.id, draft: $0.draft, approvedAt: $0.approvedAt)
        }
        // Newest run by ranAt — kept on the snapshot as `latestSearch` so
        // existing callers (TopicsStageViewModel etc.) keep working without
        // learning about full history.
        let latestSearch: SearchRunRecord? = p.searchRuns
            .max(by: { $0.ranAt < $1.ranAt })
            .map(Self.snapshot(of:))
        let cfg = p.providerConfig
        return ProjectRecord(
            id: p.id,
            name: p.name,
            createdAt: p.createdAt,
            updatedAt: p.updatedAt,
            stage: p.stage,
            inputDescription: p.inputDescription,
            materials: materials,
            problem: problem,
            problemApprovedAt: problem?.approvedAt,
            solution: solution,
            solutionApprovedAt: solution?.approvedAt,
            topics: topics,
            topicsApprovedAt: topics?.approvedAt,
            latestSearch: latestSearch,
            llmProviderId: cfg?.llmProviderId ?? LLMProviderID.claude.rawValue,
            llmModelId: cfg?.llmModelId ?? "claude-sonnet-4-6",
            quoteSelectionStrictness: QuoteSelectionStrictness(
                persistedRawValue: cfg?.quoteSelectionStrictness
            ).rawValue
        )
    }
}
