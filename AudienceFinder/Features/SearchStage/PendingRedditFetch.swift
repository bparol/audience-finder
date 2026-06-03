import Foundation

/// Held in memory on SearchStageViewModel between a successful Reddit-stage run
/// and the next LLM-stage attempt. Survives switching tabs / projects (it stays
/// on the view model instance) but not app restart. Cleared when:
///   - LLM stage succeeds (the run is now persisted, no reason to keep it)
///   - The project's fingerprint changes (user edited Problem/Solution/Topics)
///   - A fresh `runSearch()` starts (replaced by the new fetch)
struct PendingRedditFetch: Sendable {
    let bundles: [ExtractionBundle]
    let projectFingerprint: ProjectFingerprint
    let fetchedAt: Date
}
