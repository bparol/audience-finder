import Foundation

enum PromptLibraryError: LocalizedError {
    case promptNotFound(String)
    var errorDescription: String? {
        switch self {
        case .promptNotFound(let n): return "Prompt resource not found: \(n)"
        }
    }
}

/// Loads stage-specific system prompts from the app bundle. Prompts live as .md files
/// in `Resources/Prompts/` so they can be iterated without recompiling.
struct PromptLibrary: Sendable {
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func systemPrompt(for stage: Stage) throws -> String {
        let filename: String
        switch stage {
        case .problem:  filename = "problem"
        case .solution: filename = "solution"
        case .topics:   filename = "topics"
        case .search:   throw PromptLibraryError.promptNotFound("search has no chat prompt")
        }
        return try load(named: filename)
    }

    /// Loads a `.md` prompt by file name (without extension) from the bundle.
    /// Used for non-stage prompts like `quote-selection`.
    func load(named filename: String) throws -> String {
        guard let url = bundle.url(forResource: filename, withExtension: "md") else {
            throw PromptLibraryError.promptNotFound(filename + ".md")
        }
        return try String(contentsOf: url, encoding: .utf8)
    }
}
