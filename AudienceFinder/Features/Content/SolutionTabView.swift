import SwiftUI

/// The Solution tab — Draft + Chat + Approve (or ApprovalBanner if approved).
/// Self-contained: owns SolutionStageViewModel as @StateObject. Cannot affect
/// any other tab or the sidebar.
struct SolutionTabView: View {
    let project: ProjectRecord
    let onApproved: () -> Void
    let onUnapproved: () -> Void

    @StateObject private var viewModel: SolutionStageViewModel

    init(project: ProjectRecord,
         container: AppContainer,
         onApproved: @escaping () -> Void,
         onUnapproved: @escaping () -> Void) {
        self.project = project
        self.onApproved = onApproved
        self.onUnapproved = onUnapproved
        _viewModel = StateObject(wrappedValue: SolutionStageViewModel(projectID: project.id, container: container))
    }

    var body: some View {
        let _ = AppLog.ui.info("SolutionTabView.body — approved=\(viewModel.isApproved, privacy: .public) busy=\(viewModel.isBusy, privacy: .public) turns=\(viewModel.turns.count, privacy: .public)")
        VStack(alignment: .leading, spacing: 12) {
            if let approvedAt = viewModel.approvedAt {
                ApprovalBanner(
                    approvedAt: approvedAt,
                    onEdit: {
                        Task {
                            await viewModel.unapprove()
                            onUnapproved()
                        }
                    },
                    onRerun: {
                        Task {
                            await viewModel.regenerate()
                            onUnapproved()
                        }
                    }
                )
            }

            HStack(alignment: .top, spacing: 12) {
                SolutionDraftView(draft: viewModel.draft, isReadOnly: viewModel.isApproved)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 8) {
                    ChatView(
                        turns: viewModel.turns,
                        isEnabled: !viewModel.isApproved,
                        isBusy: viewModel.isBusy,
                        pendingMessage: viewModel.pendingMessage,
                        onSend: { msg in Task { await viewModel.send(msg) } }
                    )
                    .frame(maxHeight: .infinity)

                    HStack {
                        Spacer()
                        Button {
                            Task {
                                await viewModel.approve()
                                onApproved()
                            }
                        } label: {
                            Label("Approve →", systemImage: "checkmark.seal.fill")
                        }
                        .keyboardShortcut(.return, modifiers: [.command])
                        .disabled(viewModel.isApproved || viewModel.draft.isEmpty || viewModel.isBusy)
                    }
                }
                .frame(width: 380)
                .frame(maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)

            if let err = viewModel.errorText {
                Text(err).font(.callout).foregroundStyle(.red)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            AppLog.ui.info("SolutionTabView.task — load()")
            await viewModel.load()
        }
    }
}
