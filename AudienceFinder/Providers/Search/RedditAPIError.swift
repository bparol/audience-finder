import Foundation

enum RedditAPIError: LocalizedError {
    case networkFailure(detail: String)
    case rateLimited
    case decoding(detail: String)
    case http(status: Int, body: String)
    case badURL

    var errorDescription: String? {
        switch self {
        case .networkFailure(let d):  return "Reddit network: \(d)"
        case .rateLimited:            return "Reddit rate-limited the request (HTTP 429). Wait a few seconds and retry."
        case .decoding(let d):        return "Reddit decode: \(d)"
        case .http(let s, let b):     return "Reddit HTTP \(s): \(b.prefix(140))"
        case .badURL:                 return "Reddit URL could not be composed."
        }
    }
}
