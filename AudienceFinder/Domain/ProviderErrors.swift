import Foundation

enum ProviderError: LocalizedError, Sendable {
    case missingCredentials(provider: String)
    case invalidCredentials(provider: String)
    case rateLimited(retryAfter: TimeInterval?)
    case network(underlying: String)
    case invalidResponse(detail: String)
    case decoding(detail: String)
    case unsupported(detail: String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials(let p): return "Missing credentials for \(p)."
        case .invalidCredentials(let p): return "Invalid credentials for \(p)."
        case .rateLimited(let r): return r.map { "Rate limited (retry in \(Int($0))s)." } ?? "Rate limited."
        case .network(let u): return "Network error: \(u)"
        case .invalidResponse(let d): return "Invalid response: \(d)"
        case .decoding(let d): return "Decoding error: \(d)"
        case .unsupported(let d): return "Unsupported: \(d)"
        }
    }
}

enum RepositoryError: LocalizedError, Sendable {
    case projectNotFound(UUID)
    case persistenceFailure(detail: String)

    var errorDescription: String? {
        switch self {
        case .projectNotFound(let id): return "Project \(id) not found."
        case .persistenceFailure(let d): return "Persistence error: \(d)"
        }
    }
}
