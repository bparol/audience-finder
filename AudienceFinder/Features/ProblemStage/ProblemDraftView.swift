import SwiftUI

struct ProblemDraftView: View {
    let draft: ProblemDraft
    let isReadOnly: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                section("What is the problem?", text: draft.what)
                section("Who has it?", text: draft.who)
                section("How does it manifest?", text: draft.manifests)
                section("What have they tried?", text: draft.alternatives)
            }
            .padding(16)
        }
        .background(Theme.bgPane)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadiusM))
    }

    private func section(_ heading: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(heading)
                .font(.headline)
            if text.isEmpty {
                Text(isReadOnly ? "(not yet drafted)" : "Generating…")
                    .foregroundStyle(.secondary)
                    .italic()
            } else {
                Text(text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
