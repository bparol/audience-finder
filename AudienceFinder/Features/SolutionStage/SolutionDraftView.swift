import SwiftUI

struct SolutionDraftView: View {
    let draft: SolutionDraft
    let isReadOnly: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                section("What is the product?", text: draft.what)
                section("How it solves the problem", text: draft.howItSolves)
                section("What makes it different from alternatives", text: draft.differentiation)
            }
            .padding(16)
        }
        .background(Theme.bgPane)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadiusM))
    }

    private func section(_ heading: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(heading).font(.headline)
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
