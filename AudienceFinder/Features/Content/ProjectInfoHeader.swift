import SwiftUI

/// Small read-only header shown ABOVE the TabView when a project is selected.
/// Project name, LLM model, materials disclosure. No interaction state.
struct ProjectInfoHeader: View {
    let project: ProjectRecord
    let container: AppContainer
    @State private var showingProjectSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(project.name)
                    .font(.title2)
                    .bold()
                Spacer()
                Text("LLM: \(project.llmProviderId) · \(project.llmModelId)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    showingProjectSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .controlSize(.large)
                .sheet(isPresented: $showingProjectSettings) {
                    ProjectSettingsSheet(project: project, container: container)
                }
            }
            MaterialsPanel(
                materials: project.materials,
                descriptionWordCount: project.inputDescription?
                    .split(whereSeparator: { $0.isWhitespace }).count ?? 0,
                onEditInputs: { /* Plan 3 */ },
                isEditable: false
            )
        }
    }
}
