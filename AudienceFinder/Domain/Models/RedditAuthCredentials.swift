import Foundation

/// What we persist in Keychain after a successful Reddit OAuth handshake.
/// `expiresAt` is computed at exchange-time from the `expires_in` seconds Reddit
/// returns. `username` is filled in after a follow-up `GET /api/v1/me`.
struct RedditAuthCredentials: Codable, Sendable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var scope: String
    var username: String?

    var isExpired: Bool { expiresAt < Date() }
}
