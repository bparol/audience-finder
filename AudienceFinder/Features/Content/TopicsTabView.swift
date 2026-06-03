import SwiftUI

/// The Topics tab — list of search phrases + Chat + Approve.
/// Self-contained: owns TopicsStageViewModel as @StateObject. Cannot affect
/// any other tab or the sidebar.
struct TopicsTabView: View {
    let project: ProjectRecord
    let onApproved: () -> Void
    let onUnapproved: () -> Void

    @StateObject private var viewModel: TopicsStageViewModel
    @State private var newPhraseText: String = ""

    init(project: ProjectRecord,
         container: AppContainer,
         onApproved: @escaping () -> Void,
         onUnapproved: @escaping () -> Void) {
        self.project = project
        self.onApproved = onApproved
        self.onUnapproved = onUnapproved
        _viewModel = StateObject(wrappedValue: TopicsStageViewModel(projectID: project.id, container: container))
    }

    var body: some View {
        let _ = AppLog.ui.info("TopicsTabView.body — approved=\(viewModel.isApproved, privacy: .public) busy=\(viewModel.isBusy, privacy: .public) phrases=\(viewModel.draft.phrases.count, privacy: .public)")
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
                phraseListPane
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
            AppLog.ui.info("TopicsTabView.task — load()")
            await viewModel.load()
        }
    }

    private var phraseListPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Search phrases")
                    .font(.headline)
                if let ran = viewModel.latestSearchRanAt {
                    Text("· quote counts from last search (\(ran.formatted(date: .abbreviated, time: .shortened)))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            if viewModel.draft.isEmpty && !viewModel.isBusy {
                Text("No phrases yet. The assistant will draft them, or add one manually below.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                    .padding(.vertical, 8)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(viewModel.draft.phrases.enumerated()), id: \.element.id) { idx, phrase in
                        phraseRow(idx: idx, phrase: phrase)
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: .infinity)

            if !viewModel.isApproved {
                Divider()
                HStack(spacing: 8) {
                    TextField("+ Add phrase", text: $newPhraseText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addCurrentPhrase() }
                    Button("Add") { addCurrentPhrase() }
                        .disabled(newPhraseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isBusy)
                }
            }
        }
    }

    @ViewBuilder
    private func phraseRow(idx: Int, phrase: TopicPhrase) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(idx + 1).")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .trailing)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(phrase.phrase)
                        .font(.body)
                        .bold()
                    if phrase.isCustom {
                        Text("custom")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(Capsule().strokeBorder(.secondary.opacity(0.4)))
                    }
                    quoteCountBadge(for: phrase)
                }
                if !phrase.rationale.isEmpty {
                    Text(phrase.rationale)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            if !viewModel.isApproved {
                Button {
                    Task { await viewModel.removePhrase(id: phrase.id) }
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Remove phrase")
                .disabled(viewModel.isBusy)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func quoteCountBadge(for phrase: TopicPhrase) -> some View {
        // Hide until at least one search has run.
        if viewModel.latestSearchRanAt != nil {
            let count = viewModel.quoteCountByTopic[phrase.phrase] ?? 0
            let isHit = count > 0
            Text(isHit ? "\(count) quote\(count == 1 ? "" : "s")" : "0 quotes")
                .font(.caption2)
                .foregroundStyle(isHit ? Color.green : Color.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule().fill(isHit ? Color.green.opacity(0.12) : Color.secondary.opacity(0.10))
                )
        }
    }

    private func addCurrentPhrase() {
        let text = newPhraseText
        newPhraseText = ""
        Task { await viewModel.addPhrase(text) }
    }
}
