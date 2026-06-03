import Foundation

/// One Claude call that drafts a human-sounding Reddit reply to a single
/// selected quote. The prompt (Resources/Prompts/answer-generation.md) caps
/// the reply at 2-4 sentences and bans marketing-speak.
actor AnswerGenerationService {
    private let llmRegistry: LLMProviderRegistry
    private let prompts: PromptLibrary

    init(llmRegistry: LLMProviderRegistry, prompts: PromptLibrary) {
        self.llmRegistry = llmRegistry
        self.prompts = prompts
    }

    func generate(quote: SelectedQuote,
                  threadTitle: String,
                  project: ProjectRecord,
                  mentionProduct: Bool,
                  length: AnswerLength,
                  tone: AnswerTone,
                  phrases: [String] = []) async throws -> String {
        guard let providerID = LLMProviderID(rawValue: project.llmProviderId) else {
            throw ProviderError.unsupported(detail: "unknown LLM provider id \(project.llmProviderId)")
        }
        let llm = try await llmRegistry.providerOrThrow(for: providerID)
        let system = try prompts.load(named: "answer-generation")

        let userText = Self.composePrompt(quote: quote,
                                           threadTitle: threadTitle,
                                           project: project,
                                           mentionProduct: mentionProduct,
                                           length: length,
                                           tone: tone,
                                           phrases: phrases)
        AppLog.services.info("AnswerGeneration: prompt for quote=\(quote.id.uuidString, privacy: .public) chars=\(userText.count, privacy: .public) phrases=\(phrases.count, privacy: .public)\n--- PROMPT START ---\n--- SYSTEM ---\n\(system, privacy: .public)\n--- USER ---\n\(userText, privacy: .public)\n--- END PROMPT ---")
        let options = LLMOptions(model: project.llmModelId,
                                  maxTokens: length.maxTokens,
                                  temperature: 0.75,
                                  jsonSchema: nil,
                                  systemPrompt: system)
        let response = try await llm.chat([LLMMessage(role: .user, content: userText)],
                                           options: options)
        return response.content
            .trimmingCharacters(in: .whitespacesAndNewlines)
            // Strip stray quote marks Claude sometimes wraps the reply in.
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    static func composePrompt(quote: SelectedQuote,
                              threadTitle: String,
                              project: ProjectRecord,
                              mentionProduct: Bool,
                              length: AnswerLength,
                              tone: AnswerTone,
                              phrases: [String] = []) -> String {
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
        parts.append("=== Product description ===")
        parts.append(project.inputDescription?.isEmpty == false
                     ? project.inputDescription!
                     : "(none provided)")

        parts.append("")
        parts.append("=== Thread ===")
        parts.append("Title: \(threadTitle)")
        parts.append("")
        parts.append("=== Quote you are replying to ===")
        parts.append("Kind: \(quote.kind.rawValue)")
        if let author = quote.author { parts.append("Author: u/\(author)") }
        parts.append("Body:")
        parts.append(quote.body)

        if let topic = quote.matchedTopic {
            parts.append("")
            parts.append("(Audience-voice topic that surfaced this quote: \"\(topic)\")")
        }

        parts.append("")
        parts.append("=== Reply style ===")
        parts.append("Target length: \(length.sentencesHint), around \(length.charTarget) characters. This OVERRIDES the system prompt's '2-4 sentences' guidance.")
        parts.append(tone.instruction)

        let cleanedPhrases = phrases
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanedPhrases.isEmpty {
            parts.append("")
            parts.append("=== Phrases to weave in — MANDATORY DIRECTIVE ===")
            parts.append("The founder pre-selected the phrases below for THIS specific reply. You MUST surface every distinct claim from every phrase. If a phrase contains multiple claims joined by 'with', 'so', 'and', commas, etc. (e.g. 'X with Y so you can Z and W'), then X, Y, Z, AND W must all appear in the reply — none may be silently dropped. You MAY paraphrase for natural flow and conversational register; you MAY NOT drop a phrase or any of its claims. The phrase directive takes precedence over the 'Reply style' target length: if including every claim makes the reply exceed the suggested character count — even significantly — that is fine and expected. DO NOT shorten or omit content to fit the length target when phrases are listed below; honour the phrases first, length second. Override any guidance elsewhere suggesting these phrases are optional or 'raw material' — for this reply, they are required content.")
            for p in cleanedPhrases {
                parts.append("- \(p)")
            }
        }

        parts.append("")
        parts.append("=== Product mention — MANDATORY DIRECTIVE ===")
        if mentionProduct {
            parts.append("For this reply: you MUST include a brief, natural mention of the founder's product. Lead with value first — empathy, a specific observation, or a relevant anecdote — THEN, in a single short sentence or clause, mention the product by name (or as \"the tool I built\" / \"the thing I built\" if no name is given). No links. No \"check it out\". No call to action. No superlatives like amazing/great/love. The mention should read like a Redditor casually sharing what helped them, woven into the reply, not tacked on at the end. Even if it feels slightly forced — include the mention; that is what this instruction is for.")
        } else {
            parts.append("REACH MODE — STRICT. For this reply: do NOT mention the product, the founder's company, or any product name. Do not allude to building or working on a tool. The goal is to provide pure value to the author — engagement that builds account credibility, not a pitch. Override any guidance elsewhere about mentioning the product — for this specific reply, never mention it.")
        }

        return parts.joined(separator: "\n")
    }
}
