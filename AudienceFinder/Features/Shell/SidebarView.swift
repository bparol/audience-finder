import SwiftUI

struct SidebarView: View {
    let projects: [ProjectRecord]
    @Binding var selection: UUID?
    let onNewProject: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                Section("Projects") {
                    if projects.isEmpty {
                        Text("No projects yet")
                            .foregroundStyle(.secondary)
                            .font(.callout)
                    } else {
                        ForEach(projects) { project in
                            row(for: project)
                                .tag(Optional(project.id))
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            Button(action: onNewProject) {
                Label("New Project", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(10)
        }
    }

    private func row(for project: ProjectRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(project.name)
                .font(.body)
            HStack(spacing: 4) {
                Image(systemName: stageIcon(for: project.stage))
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                Text(stageLabel(for: project.stage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func stageIcon(for stage: Stage) -> String {
        switch stage {
        case .problem:  return "1.circle"
        case .solution: return "2.circle"
        case .topics:   return "3.circle"
        case .search:   return "magnifyingglass.circle"
        }
    }

    private func stageLabel(for stage: Stage) -> String {
        switch stage {
        case .problem:  return "Problem"
        case .solution: return "Solution"
        case .topics:   return "Topics"
        case .search:   return "Search"
        }
    }
}
