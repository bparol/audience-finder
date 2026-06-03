import Foundation

/// Target length of a generated reply. Char counts are guidance for Claude,
/// not hard caps — the model usually lands within ~20% of the target.
enum AnswerLength: String, CaseIterable, Identifiable, Sendable {
    case short
    case medium
    case long

    var id: String { rawValue }

    var title: String {
        switch self {
        case .short:  return "Short"
        case .medium: return "Medium"
        case .long:   return "Long"
        }
    }

    var charTarget: Int {
        switch self {
        case .short:  return 80
        case .medium: return 200
        case .long:   return 450
        }
    }

    var sentencesHint: String {
        switch self {
        case .short:  return "1 sentence"
        case .medium: return "1-2 sentences"
        case .long:   return "2-4 sentences"
        }
    }

    /// Per-call max_tokens passed to the LLM. Larger than charTarget/2 to give
    /// headroom for the model's tokenisation.
    var maxTokens: Int {
        switch self {
        case .short:  return 120
        case .medium: return 250
        case .long:   return 500
        }
    }
}

/// Tone preset for a generated reply. Each preset bundles register, sentence
/// structure cues, and energy guidance into one Claude-friendly description.
enum AnswerTone: String, CaseIterable, Identifiable, Sendable {
    case banter
    case conversational
    case considered

    var id: String { rawValue }

    var title: String {
        switch self {
        case .banter:         return "Banter"
        case .conversational: return "Conversational"
        case .considered:     return "Considered"
        }
    }

    /// Description fed into the per-call user message, tells Claude how to write.
    var instruction: String {
        switch self {
        case .banter:
            return "Tone: BANTER. Snappy, witty, dry. Lowercase register OK. Can be a one-liner if it lands. No emojis. No pleasantries. Reads like a fast Reddit reply from someone in the trenches — not a customer support rep."
        case .conversational:
            return "Tone: CONVERSATIONAL. Friendly, first-person, natural. Mirrors how a thoughtful person would reply over coffee. Some warmth, no salesy-ness."
        case .considered:
            return "Tone: CONSIDERED. Measured, slightly more deliberate. The author is wrestling with something; honor it by being specific and substantive. Still casual — not formal — but each sentence pulls weight."
        }
    }
}
