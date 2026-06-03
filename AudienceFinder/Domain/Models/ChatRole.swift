import Foundation

enum ChatRole: String, Codable, CaseIterable, Sendable {
    case user
    case assistant
    case system
}
