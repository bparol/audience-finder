import Foundation

/// Per-project strictness setting for the QuoteSelection LLM filter.
/// Persisted as `rawValue` on `ProviderConfig` (SwiftData). Maps to one of
/// three system prompt files under `Resources/Prompts/`.
enum QuoteSelectionStrictness: String, Sendable, CaseIterable, Identifiable, Equatable {
    case loose
    case balanced
    case strict

    static let `default`: QuoteSelectionStrictness = .balanced

    /// Tolerant decoder for the persistence layer — unknown / nil / empty
    /// values resolve to `.balanced` so existing projects (and any future
    /// values written by a newer build) never crash an older one.
    init(persistedRawValue raw: String?) {
        guard let raw, !raw.isEmpty, let v = QuoteSelectionStrictness(rawValue: raw) else {
            self = .default
            return
        }
        self = v
    }

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .loose:    return "Loose"
        case .balanced: return "Balanced"
        case .strict:   return "Strict"
        }
    }

    /// One-line trade-off shown on the UI card.
    var oneLineTradeoff: String {
        switch self {
        case .loose:    return "More results, some may not fit perfectly."
        case .balanced: return "Today's behavior."
        case .strict:   return "Fewer results, all well-matched."
        }
    }

    /// Short "what you'll see" hint under the trade-off line.
    var resultHint: String {
        switch self {
        case .loose:    return "≈ all candidates with any audience signal"
        case .balanced: return "≈ keep audience voice broadly; drop clear junk"
        case .strict:   return "≈ only obvious bullseyes survive"
        }
    }

    /// Filename (no extension) under `Resources/Prompts/` containing the
    /// system prompt for this strictness.
    var promptFilename: String {
        switch self {
        case .loose:    return "quote-selection-loose"
        case .balanced: return "quote-selection-balanced"
        case .strict:   return "quote-selection-strict"
        }
    }
}
