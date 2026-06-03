import Foundation

/// Strips the common envelopes Claude likes to wrap JSON in — ```json fences,
/// leading prose, trailing prose — and returns just the JSON object substring.
/// Idempotent on already-clean JSON.
enum JSONExtractor {
    static func extract(from text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip ``` or ```json opening fence + closing ```.
        if s.hasPrefix("```") {
            if let firstNewline = s.firstIndex(of: "\n") {
                s = String(s[s.index(after: firstNewline)...])
            }
            if s.hasSuffix("```") {
                s = String(s.dropLast(3))
            }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // If anything still surrounds the JSON, grab from the first '{' to the
        // matching last '}'. This also handles "Here is the JSON: {...}" prose.
        if !s.hasPrefix("{"),
           let firstBrace = s.firstIndex(of: "{"),
           let lastBrace = s.lastIndex(of: "}"),
           firstBrace <= lastBrace {
            s = String(s[firstBrace...lastBrace])
        }

        return s
    }
}
