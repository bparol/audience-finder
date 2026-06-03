import Foundation

/// Persists the user's Hacker News username to UserDefaults. No secret — HN
/// usernames are public.
final class HNAccountStore: @unchecked Sendable {
    static let userDefaultsKey = "audiencefinder.hn.username"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var username: String? {
        let raw = defaults.string(forKey: Self.userDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (raw?.isEmpty ?? true) ? nil : raw
    }

    func setUsername(_ name: String?) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let t = trimmed, !t.isEmpty {
            defaults.set(t, forKey: Self.userDefaultsKey)
        } else {
            defaults.removeObject(forKey: Self.userDefaultsKey)
        }
    }
}
