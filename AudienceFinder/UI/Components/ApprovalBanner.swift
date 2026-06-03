import SwiftUI

struct ApprovalBanner: View {
    let approvedAt: Date
    let onEdit: () -> Void
    /// When provided, surfaces a 'Re-run' button next to Edit that regenerates
    /// the stage from scratch (unapprove → wipe chat → rerun the initial
    /// LLM generation). Optional so this banner is reusable by surfaces that
    /// don't have a regenerate path.
    var onRerun: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(Theme.approvalAccent)
            Text("Approved \(approvedAt.formatted(date: .abbreviated, time: .shortened)) · viewing only")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Edit", action: onEdit)
                .buttonStyle(.borderless)
            if let onRerun {
                Button("Re-run", action: onRerun)
                    .buttonStyle(.borderless)
                    .help("Discard this draft and generate a fresh one from scratch — clears the chat history and removes approval.")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.approvalBackground, in: RoundedRectangle(cornerRadius: Theme.cornerRadiusS))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadiusS)
                .strokeBorder(Theme.approvalAccent.opacity(0.25), lineWidth: 1)
        )
    }
}
