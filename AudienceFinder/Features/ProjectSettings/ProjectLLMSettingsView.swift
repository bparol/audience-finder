import SwiftUI

/// Project Settings → LLM tab body. Lets the user pick a strictness level
/// (Loose / Balanced / Strict) which swaps the system prompt the
/// QuoteSelectionService loads for the next search run.
struct ProjectLLMSettingsView: View {
    @StateObject private var store: ProjectLLMSettingsStore

    init(projectID: UUID, container: AppContainer) {
        _store = StateObject(wrappedValue: ProjectLLMSettingsStore(projectID: projectID, container: container))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("LLM filter strictness").font(.headline)
                Text("Controls how aggressively the LLM prunes Reddit candidates during search.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 8) {
                ForEach(QuoteSelectionStrictness.allCases) { option in
                    card(for: option)
                }
            }

            Text("Applies to the next search run.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func card(for option: QuoteSelectionStrictness) -> some View {
        let isSelected = store.strictness == option
        Button {
            store.set(option)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 18, alignment: .center)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(option.displayName)
                            .font(.callout)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                        if option == .default {
                            Text("(default)")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Text(option.oneLineTradeoff)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(option.resultHint)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(
                isSelected ? Theme.subtle : Color.clear,
                in: RoundedRectangle(cornerRadius: Theme.cornerRadiusS)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadiusS)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Theme.stroke, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Set strictness to \(option.displayName)")
    }
}
