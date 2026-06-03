import Foundation

/// Single Claude pass that filters candidate posts/comments down to genuine audience voice.
actor QuoteSelectionService {
    private let llmRegistry: LLMProviderRegistry
    private let prompts: PromptLibrary
    private let decoder: JSONDecoder

    init(llmRegistry: LLMProviderRegistry,
         prompts: PromptLibrary,
         decoder: JSONDecoder = JSONDecoder()) {
        self.llmRegistry = llmRegistry
        self.prompts = prompts
        self.decoder = decoder
    }

    func select(bundles: [ExtractionBundle],
                project: ProjectRecord,
                excludingAuthor: String? = nil) async throws -> [SelectedQuote] {
        guard !bundles.isEmpty else { return [] }
        guard let providerID = LLMProviderID(rawValue: project.llmProviderId) else {
            throw ProviderError.unsupported(detail: "unknown LLM provider id \(project.llmProviderId)")
        }
        let llm = try await llmRegistry.providerOrThrow(for: providerID)
        let strictness = QuoteSelectionStrictness(
            persistedRawValue: project.quoteSelectionStrictness
        )
        AppLog.services.info("QuoteSelection: strictness=\(strictness.rawValue, privacy: .public) prompt=\(strictness.promptFilename, privacy: .public)")
        let system = try prompts.load(named: strictness.promptFilename)

        // Strip the user's own posts/comments — they're the researcher, not
        // audience voice. Their replies are visible elsewhere (My last comments,
        // inline under quotes) but should never qualify as a quote to surface.
        let cleaned = Self.stripAuthored(bundles: bundles, username: excludingAuthor)
        let postCount    = cleaned.count
        let commentCount = cleaned.reduce(0) { $0 + $1.comments.count }
        let droppedPosts    = bundles.count - cleaned.count
        let droppedComments = bundles.reduce(0) { $0 + $1.comments.count } - commentCount
        if droppedPosts + droppedComments > 0 {
            AppLog.services.info("QuoteSelection: stripped \(droppedPosts, privacy: .public) post(s) + \(droppedComments, privacy: .public) comment(s) authored by u/\(excludingAuthor ?? "?", privacy: .public)")
        }
        AppLog.services.info("QuoteSelection: sending \(postCount, privacy: .public) post(s) + \(commentCount, privacy: .public) comment(s) = \(postCount + commentCount, privacy: .public) total candidates to Claude")

        let userText = Self.composeCandidatePrompt(bundles: cleaned, project: project)
        AppLog.services.info("QuoteSelection: prompt size \(userText.count, privacy: .public) chars (≈\(userText.count / 4, privacy: .public) tokens)")

        let options = LLMOptions(model: project.llmModelId,
                                  maxTokens: 4096,
                                  temperature: 0.2,
                                  jsonSchema: nil,
                                  systemPrompt: system)
        let response = try await llm.chat([LLMMessage(role: .user, content: userText)],
                                           options: options)

        let parsed = try parseResponse(response.content)
        AppLog.services.info("QuoteSelection: Claude kept \(parsed.selected.count, privacy: .public) of \(postCount + commentCount, privacy: .public) candidates")
        for sel in parsed.selected {
            AppLog.services.info("QuoteSelection: KEEP \(sel.kind, privacy: .public) id=\(sel.redditID, privacy: .public) — \(sel.rationale.prefix(120), privacy: .public)")
        }

        let hydrated = Self.hydrate(selected: parsed.selected, bundles: cleaned)
        let dropped = parsed.selected.count - hydrated.count
        if dropped > 0 {
            AppLog.services.error("QuoteSelection: \(dropped, privacy: .public) selection(s) referenced unknown ids — dropped during hydration")
        }
        AppLog.services.info("QuoteSelection: hydrated → \(hydrated.count, privacy: .public) SelectedQuote(s)")
        return hydrated
    }

    // MARK: - Wire types

    struct SelectionResponse: Codable, Equatable, Sendable {
        let selected: [Selected]
    }

    struct Selected: Codable, Equatable, Sendable {
        let redditID: String
        let kind: String
        let rationale: String
        let matchedTopic: String?
    }

    // MARK: - Helpers

    private func parseResponse(_ text: String) throws -> SelectionResponse {
        let cleaned = JSONExtractor.extract(from: text)
        guard let data = cleaned.data(using: .utf8) else {
            throw ProviderError.decoding(detail: "could not encode LLM content as UTF-8")
        }
        do {
            return try decoder.decode(SelectionResponse.self, from: data)
        } catch {
            AppLog.services.error("QuoteSelection: decode failed — raw (first 2000 chars): \(text.prefix(2000), privacy: .public)")
            throw ProviderError.decoding(detail: "quote-selection JSON: \(error.localizedDescription)")
        }
    }

    /// Drops the post entirely when the user authored it, and removes any
    /// comments by the user from each bundle's comment list. Case-insensitive
    /// match. No-op when username is nil/empty.
    static func stripAuthored(bundles: [ExtractionBundle], username: String?) -> [ExtractionBundle] {
        guard let raw = username?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return bundles }
        return bundles.compactMap { bundle -> ExtractionBundle? in
            if bundle.post.author?.lowercased() == raw { return nil }
            let filteredComments = bundle.comments.filter { $0.author?.lowercased() != raw }
            return ExtractionBundle(post: bundle.post,
                                     matchedTopic: bundle.matchedTopic,
                                     comments: filteredComments)
        }
    }

    /// Looks up each `Selected` row in the original bundles and projects a SelectedQuote.
    /// Rows referencing unknown ids are dropped (Claude shouldn't invent them; if it does
    /// we don't try to fake content).
    static func hydrate(selected: [Selected], bundles: [ExtractionBundle]) -> [SelectedQuote] {
        var postIndex: [String: (ExtractionBundle, Post)] = [:]
        var commentIndex: [String: (ExtractionBundle, Comment)] = [:]
        for b in bundles {
            postIndex[b.post.id] = (b, b.post)
            for c in b.comments {
                commentIndex[c.id] = (b, c)
            }
        }

        return selected.compactMap { sel -> SelectedQuote? in
            switch sel.kind {
            case "post":
                guard let (bundle, post) = postIndex[sel.redditID] else { return nil }
                return SelectedQuote(
                    kind: .post,
                    itemID: post.id,
                    author: post.author,
                    body: post.selftext.isEmpty ? post.title : "\(post.title)\n\n\(post.selftext)",
                    permalink: post.permalink,
                    score: post.score,
                    rationale: sel.rationale,
                    matchedTopic: sel.matchedTopic ?? bundle.matchedTopic,
                    createdUTC: post.createdUTC
                )
            case "comment":
                guard let (bundle, comment) = commentIndex[sel.redditID] else { return nil }
                return SelectedQuote(
                    kind: .comment,
                    itemID: comment.id,
                    author: comment.author,
                    body: comment.body,
                    permalink: comment.permalink,
                    score: comment.score,
                    rationale: sel.rationale,
                    matchedTopic: sel.matchedTopic ?? bundle.matchedTopic,
                    createdUTC: comment.createdUTC
                )
            default:
                return nil
            }
        }
    }

    /// Per-item body cap to keep input tokens under Anthropic's per-minute cap.
    /// Title is never truncated — it carries the strongest filter signal per byte.
    static let bodyCharLimit = 600

    static func composeCandidatePrompt(bundles: [ExtractionBundle], project: ProjectRecord) -> String {
        var parts: [String] = []
        parts.append("=== Approved Problem ===")
        if let problem = project.problem {
            let p = problem.draft
            parts.append("What is the problem?\n\(p.what)")
            parts.append("Who has it?\n\(p.who)")
            parts.append("How does it manifest?\n\(p.manifests)")
            parts.append("What have they tried?\n\(p.alternatives)")
        }
        parts.append("")
        parts.append("=== Approved Solution ===")
        if let solution = project.solution {
            let s = solution.draft
            parts.append("What is the product?\n\(s.what)")
            parts.append("How it solves the problem:\n\(s.howItSolves)")
            parts.append("Differentiation:\n\(s.differentiation)")
        }

        parts.append("")
        parts.append("=== Candidates ===")
        for bundle in bundles {
            parts.append("")
            let sourceLabelText: String
            switch bundle.post.platform {
            case .reddit:     sourceLabelText = "subreddit=r/\(bundle.post.sourceLabel)"
            case .hackerNews: sourceLabelText = "source=\(bundle.post.sourceLabel)"
            }
            parts.append("[POST] id=\(bundle.post.id) \(sourceLabelText) score=\(bundle.post.score) topic=\"\(bundle.matchedTopic)\"")
            parts.append("title: \(bundle.post.title)")
            if !bundle.post.selftext.isEmpty {
                parts.append("body: \(truncate(bundle.post.selftext))")
            }
            for c in bundle.comments {
                parts.append("[COMMENT] id=\(c.id) score=\(c.score) parent_post=\(bundle.post.id)")
                parts.append("body: \(truncate(c.body))")
            }
        }
        return parts.joined(separator: "\n")
    }

    private static func truncate(_ s: String) -> String {
        guard s.count > bodyCharLimit else { return s }
        let idx = s.index(s.startIndex, offsetBy: bodyCharLimit)
        return s[..<idx] + "…"
    }
}
