import Foundation

enum MarkdownIngestor {
    static func contentType(forExtension ext: String) -> ContentType {
        switch ext.lowercased() {
        case "md", "markdown": return .markdown
        case "txt", "text":    return .plainText
        case "json":           return .json
        case "swift", "js", "ts", "py", "html", "css":
                                return .sourceCode
        default:               return .plainText
        }
    }

    /// Read a file as UTF-8 text. Returns nil for unreadable / binary files.
    static func readText(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func byteSize(at url: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }
}
