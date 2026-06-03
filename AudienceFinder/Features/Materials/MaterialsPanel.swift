import SwiftUI

struct MaterialsPanel: View {
    let materials: [MaterialRecord]
    let descriptionWordCount: Int
    let onEditInputs: () -> Void
    let isEditable: Bool

    private var totalChars: Int {
        materials.map(\.content.count).reduce(0, +)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.text")
                .foregroundStyle(.tertiary)
            Text(summaryLabel)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Edit inputs", action: onEditInputs)
                .disabled(!isEditable)
                .font(.callout)
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.subtle, in: RoundedRectangle(cornerRadius: Theme.cornerRadiusS))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadiusS)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        )
    }

    private var summaryLabel: String {
        let descPart = descriptionWordCount > 0
            ? "Description (\(descriptionWordCount) words)"
            : "Description (none)"
        let matPart = "Materials: \(materials.count) files (~\(totalChars / 4) tokens)"
        return descPart + " · " + matPart
    }
}
