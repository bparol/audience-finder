import SwiftUI

/// Semantic design tokens. All colors are derived from system colors or
/// `Color.primary` / `Color.accentColor` so they adapt cleanly to light and
/// dark mode without per-mode definitions.
enum Theme {

    // MARK: - Shape & spacing

    static let cornerRadiusS: CGFloat = 6
    static let cornerRadiusM: CGFloat = 10
    static let cornerRadiusL: CGFloat = 14

    static let paneInset: CGFloat = 16
    static let cardInset: CGFloat = 16
    static let cardSpacing: CGFloat = 12
    static let sectionGap: CGFloat = 12

    // MARK: - Surfaces

    /// The main window background. SwiftUI paints this for us in most places.
    static let window = Color(nsColor: .windowBackgroundColor)
    /// A raised card surface that sits on top of `window`.
    static let card = Color(nsColor: .controlBackgroundColor)
    /// "Done" card — used for thread cards where the user has already replied
    /// to every quote. Transparent fill so the card visually disappears into
    /// whatever the app's window background is rendering, including any
    /// vibrancy / material layers underneath.
    static let cardDone = Color.clear
    /// A subtly recessed surface (chips, callouts, inline editors).
    static let subtle = Color.primary.opacity(0.05)

    // Legacy aliases — keep older call sites compiling.
    static var bgPane: Color { card }
    static var bgSurface: Color { window }

    // MARK: - Strokes

    /// Hairline outline for cards and inputs.
    static let stroke = Color.primary.opacity(0.08)
    /// Slightly stronger row separator.
    static let strokeStrong = Color.primary.opacity(0.14)
    /// Lighter outline for "done" cards. Faint but visible so the card shape
    /// is still readable when the fill is transparent.
    static let strokeDone = Color.primary.opacity(0.06)

    // MARK: - Accent treatments

    /// Background for small accent chips (subreddit, custom badges).
    static let chipBackground = Color.accentColor.opacity(0.14)
    static let chipForeground = Color.accentColor
    /// Low-tint callout background — used for the LLM rationale block.
    static let calloutBackground = Color.accentColor.opacity(0.07)
    /// Vertical rule used to visually nest quotes under their parent post.
    static let nestingRule = Color.accentColor.opacity(0.40)

    // MARK: - Status

    static let approvalBackground = Color.green.opacity(0.10)
    static let approvalAccent = Color.green

    // MARK: - Neutral control tint

    /// Used for buttons / segmented controls that should NOT scream for
    /// attention with the system accent (blue). Reads as a clean gray in
    /// both light and dark mode.
    static let controlTint = Color(nsColor: NSColor(white: 0.45, alpha: 1.0))
    static let controlTintForeground = Color.white
}

// MARK: - Card style modifier

extension View {
    /// Applies the standard card treatment: rounded fill + hairline border.
    /// Pass `done: true` for the quieter recessed look used by thread cards
    /// where every quote has already been answered by the user.
    func themedCard(padding: CGFloat = Theme.cardInset,
                    radius: CGFloat = Theme.cornerRadiusM,
                    done: Bool = false) -> some View {
        let fill = done ? Theme.cardDone : Theme.card
        let stroke = done ? Theme.strokeDone : Theme.stroke
        return self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(stroke, lineWidth: 1)
            )
    }
}
