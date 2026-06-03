import Foundation
import SwiftUI

/// Per-project store for the LLM strictness setting. Loads the current value
/// from the project on init; writes through to ProjectService on every
/// change so the next search run picks up the new prompt without any
/// "Save" affordance.
@MainActor
final class ProjectLLMSettingsStore: ObservableObject {
    let projectID: UUID
    @Published var strictness: QuoteSelectionStrictness = .default

    private let container: AppContainer
    private var isApplyingRemoteValue = false

    init(projectID: UUID, container: AppContainer) {
        self.projectID = projectID
        self.container = container
        Task { await self.reload() }
    }

    /// Re-read the project record and update `strictness` without writing
    /// back. Used on init and any time the sheet opens fresh.
    func reload() async {
        do {
            guard let project = try await container.projectService.loadProject(id: projectID) else {
                AppLog.ui.error("ProjectLLMSettingsStore: project not found id=\(self.projectID.uuidString, privacy: .public)")
                return
            }
            isApplyingRemoteValue = true
            strictness = QuoteSelectionStrictness(persistedRawValue: project.quoteSelectionStrictness)
            isApplyingRemoteValue = false
        } catch {
            AppLog.ui.error("ProjectLLMSettingsStore.reload failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// User-driven change. Writes through to ProjectService immediately.
    func set(_ value: QuoteSelectionStrictness) {
        guard value != strictness else { return }
        strictness = value
        Task { [projectID, container] in
            do {
                try await container.projectService.setQuoteSelectionStrictness(
                    projectID: projectID,
                    strictness: value
                )
                AppLog.ui.info("ProjectLLMSettingsStore: persisted strictness=\(value.rawValue, privacy: .public) project=\(projectID.uuidString, privacy: .public)")
            } catch {
                AppLog.ui.error("ProjectLLMSettingsStore.set failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
