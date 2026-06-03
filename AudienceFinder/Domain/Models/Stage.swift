import Foundation

enum Stage: String, Codable, CaseIterable, Sendable {
    case problem
    case solution
    case topics
    case search

    var next: Stage? {
        switch self {
        case .problem: return .solution
        case .solution: return .topics
        case .topics: return .search
        case .search: return nil
        }
    }
}
