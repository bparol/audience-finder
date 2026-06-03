import Foundation

/// Sanitizes a topic phrase for safe submission to Reddit's `/search.json` `q`
/// parameter, per the Reddit query construction spec at
/// `reddit/Prompts/reddit_search.md`.
///
/// Lucene-reserved characters that would break or distort the query are
/// stripped (`+ & | ! ( ) { } [ ] ^ ~ * ? : \ / -`). Double quotes are
/// preserved when balanced (opt-in exact-phrase markers per the spec);
/// unbalanced quotes are stripped to avoid Reddit choking on a half-phrase.
/// Apostrophes survive (mid-word contractions like "I'm" / "don't"). URL
/// encoding is handled separately by `URLQueryItem`.
enum RedditQuerySanitizer {
    static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.letters
            .union(.decimalDigits)
            .union(.whitespaces)
            .union(CharacterSet(charactersIn: "'\""))

        let kept = String(String.UnicodeScalarView(
            raw.unicodeScalars.filter { allowed.contains($0) }
        ))

        // Unbalanced double quotes — drop them all.
        let quoteCount = kept.filter { $0 == "\"" }.count
        let balanced = (quoteCount % 2 == 0)
            ? kept
            : kept.replacingOccurrences(of: "\"", with: "")

        // Collapse whitespace runs and trim edges.
        return balanced
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}
