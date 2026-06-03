import Foundation

enum ContentType: String, Codable, CaseIterable, Sendable {
    case markdown
    case plainText
    case sourceCode
    case json

    /// Header injected ahead of the content when feeding non-markdown to the LLM.
    var llmHeader: String {
        switch self {
        case .markdown:   return ""
        case .plainText:  return "--- plain text ---"
        case .sourceCode: return "--- source file ---"
        case .json:       return "--- json ---"
        }
    }
}
