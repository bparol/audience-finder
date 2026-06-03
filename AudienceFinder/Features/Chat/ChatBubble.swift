import SwiftUI

struct ChatBubble: View {
    let turn: ConversationTurn
    var pending: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if turn.role == .user { Spacer(minLength: 40) }
            VStack(alignment: alignment, spacing: 3) {
                Text(roleLabel)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text(turn.content)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .opacity(pending ? 0.45 : 1.0)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(background, in: RoundedRectangle(cornerRadius: Theme.cornerRadiusM))
                    .overlay {
                        if pending {
                            PendingBorderOverlay(cornerRadius: Theme.cornerRadiusM)
                        }
                    }
            }
            if turn.role == .assistant { Spacer(minLength: 40) }
        }
    }

    private var alignment: HorizontalAlignment {
        turn.role == .user ? .trailing : .leading
    }

    private var roleLabel: String {
        switch turn.role {
        case .user: return "You"
        case .assistant: return "Assistant"
        case .system: return "System"
        }
    }

    private var background: Color {
        switch turn.role {
        case .user: return Theme.chipBackground
        case .assistant: return Theme.subtle
        case .system: return Color.yellow.opacity(0.10)
        }
    }
}
