import Foundation

enum HNAlgoliaError: Error, LocalizedError {
    case badURL
    case networkFailure(detail: String)
    case http(status: Int, body: String)
    case decoding(detail: String)

    var errorDescription: String? {
        switch self {
        case .badURL:                      return "Couldn't build the HN Algolia URL."
        case .networkFailure(let detail):  return "HN network error: \(detail)"
        case .http(let status, let body):  return "HN HTTP \(status): \(body.prefix(200))"
        case .decoding(let detail):        return "HN response decode failed: \(detail)"
        }
    }
}
