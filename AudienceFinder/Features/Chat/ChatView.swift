import SwiftUI

struct ChatView: View {
    let turns: [ConversationTurn]
    let isEnabled: Bool
    let isBusy: Bool
    let pendingMessage: String?
    let onSend: (String) -> Void

    @State private var input: String = ""

    /// Sentinel UUID for the optimistic pending bubble — stable across re-renders.
    private static let pendingTurnID = UUID()

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(turns) { turn in
                            ChatBubble(turn: turn).id(turn.id)
                        }
                        if let pending = pendingMessage, !pending.isEmpty {
                            ChatBubble(turn: ConversationTurn(id: Self.pendingTurnID,
                                                               role: .user,
                                                               content: pending,
                                                               timestamp: Date()),
                                        pending: true)
                                .id("pending")
                        }
                    }
                    .padding(12)
                }
                .onChange(of: turns.count) { _, _ in
                    if let last = turns.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                .onChange(of: pendingMessage) { _, newValue in
                    if newValue != nil {
                        withAnimation { proxy.scrollTo("pending", anchor: .bottom) }
                    }
                }
            }

            Divider()

            HStack(alignment: .bottom) {
                TextEditor(text: $input)
                    .frame(minHeight: 44, maxHeight: 120)
                    .disabled(!isEnabled || isBusy)
                Button {
                    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    onSend(text)
                    input = ""
                } label: {
                    if isBusy { ProgressView() } else { Image(systemName: "arrow.up.circle.fill").imageScale(.large) }
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled || isBusy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(8)
            .background(Theme.bgSurface)
        }
        .background(Theme.bgPane)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadiusM))
    }
}
