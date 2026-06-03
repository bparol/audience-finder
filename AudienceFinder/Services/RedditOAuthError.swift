import Foundation

enum RedditOAuthError: LocalizedError {
    case missingClientID
    case userCancelled
    case stateMismatch
    case missingCode
    case tokenExchange(detail: String)
    case meLookup(detail: String)
    case network(detail: String)

    var errorDescription: String? {
        switch self {
        case .missingClientID:        return "Reddit client ID not configured. Paste it in Settings → Connections → Reddit."
        case .userCancelled:          return "Reddit sign-in cancelled."
        case .stateMismatch:          return "OAuth state mismatch — possible CSRF; sign-in aborted."
        case .missingCode:            return "Reddit did not return an authorization code."
        case .tokenExchange(let d):   return "Reddit token exchange failed: \(d)"
        case .meLookup(let d):        return "Could not read your Reddit username: \(d)"
        case .network(let d):         return "Network error: \(d)"
        }
    }
}
