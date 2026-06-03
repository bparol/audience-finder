import SwiftUI

/// The App shell.
///
/// Owns: project list, selection, and the new-project sheet.
/// Layout: NavigationSplitView with sidebar (project list) and content view.
///
/// Data flow:
///  - Sidebar → MainWindowView: selection changes via `$selectedProjectID`,
///    and "+ New Project" tap toggles the sheet.
///  - MainWindowView → ProjectContentView: passes the resolved project and
///    the container DOWN. ProjectContentView reads, never writes.
///  - ProjectContentView → MainWindowView: ONE callback,
///    `onProjectChanged()`, fires when something the sidebar might want to
///    re-render happened (e.g. stage advanced after Approve).
///
/// The sidebar's own contents (project list, "+ New Project") are NEVER
/// re-rendered as a side effect of anything inside ProjectContentView.
/// MainWindowView only refreshes the project list when:
///  1. The app launches (initial `.task { await reload() }`).
///  2. A new project is created (NewProjectSheet's onCreated callback).
///  3. ProjectContentView fires `onProjectChanged()` (e.g. stage advance).
@MainActor
struct MainWindowView: View {
    @Environment(\.appContainer) private var container: AppContainer?
    @State private var projects: [ProjectRecord] = []
    @State private var selectedProjectID: UUID?
    @State private var showingNewProject = false
    @State private var loadError: String?

    var body: some View {
        let _ = AppLog.ui.debug("MainWindowView.body — projects=\(projects.count, privacy: .public) selected=\(selectedProjectID?.uuidString ?? "nil", privacy: .public)")
        NavigationSplitView {
            SidebarView(
                projects: projects,
                selection: $selectedProjectID,
                onNewProject: {
                    AppLog.ui.info("user tapped New Project")
                    showingNewProject = true
                }
            )
            .frame(minWidth: 220)
        } detail: {
            detailContent
        }
        .task {
            AppLog.ui.info("MainWindowView.task — initial reload")
            await reload()
        }
        .sheet(isPresented: $showingNewProject) { newProjectSheet }
        .alert("Load error",
               isPresented: .constant(loadError != nil),
               actions: { Button("OK") { loadError = nil } },
               message: { Text(loadError ?? "") })
    }

    @ViewBuilder
    private var detailContent: some View {
        if let container {
            ProjectContentView(
                project: selectedProject,
                container: container,
                onProjectChanged: {
                    AppLog.ui.info("MainWindowView: onProjectChanged → reloading sidebar")
                    Task { await reload() }
                }
            )
        } else {
            Text("Container not ready").padding(40)
        }
    }

    @ViewBuilder
    private var newProjectSheet: some View {
        if let container {
            NewProjectSheet(
                container: container,
                onCreated: { project in
                    AppLog.ui.info("NewProjectSheet: created \(project.name, privacy: .public)")
                    showingNewProject = false
                    selectedProjectID = project.id
                    Task { await reload() }
                },
                onCancel: { showingNewProject = false }
            )
        } else {
            Text("Container not ready").padding(40)
        }
    }

    private var selectedProject: ProjectRecord? {
        guard let id = selectedProjectID else { return nil }
        return projects.first(where: { $0.id == id })
    }

    private func reload() async {
        guard let container else {
            AppLog.ui.error("MainWindowView.reload: no container")
            return
        }
        AppLog.ui.info("MainWindowView.reload — fetching projects")
        do {
            let list = try await container.projectService.listProjects()
            projects = list
            AppLog.ui.info("MainWindowView.reload — \(list.count, privacy: .public) project(s): \(list.map(\.name).joined(separator: ", "), privacy: .public)")
        } catch {
            AppLog.ui.error("MainWindowView.reload failed: \(error.localizedDescription, privacy: .public)")
            loadError = error.localizedDescription
        }
    }
}
