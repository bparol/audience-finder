import Foundation

/// Pretty-prints a JSON string with sorted keys and JSONSerialization's default
/// indentation. Returns the original string unchanged when the input isn't
/// valid JSON, so the helper is safe to call on any wire body.
enum PrettyJSON {
    static func format(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let formatted = try? JSONSerialization.data(
                  withJSONObject: obj,
                  options: [.prettyPrinted, .sortedKeys]),
              let s = String(data: formatted, encoding: .utf8)
        else { return raw }
        return s
    }
}
