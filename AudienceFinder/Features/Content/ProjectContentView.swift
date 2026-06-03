import SwiftUI

/// The right pane / "content view" of the App.
///
/// Contract:
///  - INPUT (sidebar → content): `project` and `container`. When the user
///    picks a project in the sidebar, this view receives it and shows the
///    project's 4 stages as tabs. When no project is selected, shows the
///    empty state.
///  - OUTPUT (content → sidebar): only `onProjectChanged()`, fired when a
///    persistence-level change happens that the sidebar needs to refresh
///    its list/badges for (e.g. approve advances `project.stage`).
///
/// Owns:
///  - `selectedTab` — which of the 4 stage tabs is showing. Initialized
///    from the project's persisted stage on first appearance.
///
/// Does NOT own:
///  - the selection in the sidebar (that lives in MainWindowView)
///  - any per-stage data (each TabView's child owns its own state)
struct ProjectContentView: View {
    let project: ProjectRecord?
    let container: AppContainer
    let onProjectChanged: () -> Void

    @State private var selectedTab: Stage = .problem

    var body: some View {
        if let project {
            loaded(project: project)
        } else {
            emptyState
        }
    }

    @ViewBuilder
    private func loaded(project: ProjectRecord) -> some View {
        let _ = AppLog.ui.info("ProjectContentView.loaded — project=\(project.name, privacy: .public) projectStage=\(project.stage.rawValue, privacy: .public) selectedTab=\(selectedTab.rawValue, privacy: .public)")
        VStack(alignment: .leading, spacing: 0) {
            ProjectInfoHeader(project: project, container: container)
                .padding(16)

            TabView(selection: $selectedTab) {
                ProblemTabView(
                    project: project,
                    container: container,
                    onApproved: {
                        AppLog.ui.info("Content: Problem approved → tab=.solution")
                        selectedTab = .solution
                        onProjectChanged()
                    },
                    onUnapproved: {
                        AppLog.ui.info("Content: Problem unapproved → tab=.problem")
                        selectedTab = .problem
                        onProjectChanged()
                    }
                )
                .tabItem { Label("Problem", systemImage: "1.circle") }
                .tag(Stage.problem)

                SolutionTabView(
                    project: project,
                    container: container,
                    onApproved: {
                        AppLog.ui.info("Content: Solution approved → tab=.topics")
                        selectedTab = .topics
                        onProjectChanged()
                    },
                    onUnapproved: {
                        AppLog.ui.info("Content: Solution unapproved → tab=.solution")
                        selectedTab = .solution
                        onProjectChanged()
                    }
                )
                .tabItem { Label("Solution", systemImage: "2.circle") }
                .tag(Stage.solution)

                TopicsTabView(
                    project: project,
                    container: container,
                    onApproved: {
                        AppLog.ui.info("Content: Topics approved → tab=.search")
                        selectedTab = .search
                        onProjectChanged()
                    },
                    onUnapproved: {
                        AppLog.ui.info("Content: Topics unapproved → tab=.topics")
                        selectedTab = .topics
                        onProjectChanged()
                    }
                )
                    .tabItem { Label("Topics", systemImage: "3.circle") }
                    .tag(Stage.topics)

                SearchTabView(
                    project: project,
                    container: container,
                    onProjectChanged: onProjectChanged
                )
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                    .tag(Stage.search)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: project.id) {
            // When the user picks a different project in the sidebar, jump to
            // that project's natural stage. Within a single project session,
            // pill clicks / approvals override.
            AppLog.ui.info("ProjectContentView.task(id: \(project.id.uuidString, privacy: .public)) — selectedTab=\(project.stage.rawValue, privacy: .public)")
            selectedTab = project.stage
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "No Project Selected",
            systemImage: "doc.text.magnifyingglass",
            description: Text("Pick a project from the sidebar or create a new one.")
        )
    }
}
