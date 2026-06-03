import Foundation
import CryptoKit

extension UUID {
    /// Deterministic UUID derived from a string. Same input always produces the
    /// same UUID — used to give synthetic post-quotes a stable id so per-quote
    /// VM state (collapse overrides, generated answers, length/tone choices)
    /// survives re-renders and app launches.
    static func stable(from string: String) -> UUID {
        let digest = Insecure.MD5.hash(data: Data(string.utf8))
        var bytes = Array(digest)
        // Set version (4) and variant bits so the result is a structurally
        // valid UUID, while keeping determinism (it's MD5-based, not random).
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let formatted =
            "\(hex.prefix(8))-" +
            "\(hex.dropFirst(8).prefix(4))-" +
            "\(hex.dropFirst(12).prefix(4))-" +
            "\(hex.dropFirst(16).prefix(4))-" +
            "\(hex.dropFirst(20).prefix(12))"
        return UUID(uuidString: formatted) ?? UUID()
    }
}
