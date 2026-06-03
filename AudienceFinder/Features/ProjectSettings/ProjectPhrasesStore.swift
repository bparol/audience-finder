import Foundation
import SwiftUI

/// Per-project store for user-added phrases. Persists to UserDefaults under a
/// per-project key so phrases in one project don't leak into another.
@MainActor
final class ProjectPhrasesStore: ObservableObject {
    @Published private(set) var phrases: [ProjectPhrase] = []
    let projectID: UUID

    init(projectID: UUID) {
        self.projectID = projectID
        self.phrases = Self.load(projectID: projectID)
    }

    /// Re-read the per-project phrases from UserDefaults. Useful for surfaces
    /// (e.g. the Search tab's phrase picker) that hold their own store instance
    /// and need to pick up edits made elsewhere — Settings sheet, in particular.
    func reload() {
        phrases = Self.load(projectID: projectID)
    }

    private static func key(for projectID: UUID) -> String {
        "audiencefinder.projectPhrases.\(projectID.uuidString)"
    }

    private static func load(projectID: UUID) -> [ProjectPhrase] {
        guard let data = UserDefaults.standard.data(forKey: key(for: projectID)) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ProjectPhrase].self, from: data)) ?? []
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(phrases) {
            UserDefaults.standard.set(data, forKey: Self.key(for: projectID))
        }
    }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // Newest first.
        phrases.insert(ProjectPhrase(text: trimmed), at: 0)
        persist()
    }

    func delete(id: UUID) {
        phrases.removeAll(where: { $0.id == id })
        persist()
    }
}
