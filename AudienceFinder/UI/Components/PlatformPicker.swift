import SwiftUI

/// Leading-aligned tab strip for switching between social platforms in the
/// Search results pane. Persists the user's last selection in
/// UserDefaults via the `@AppStorage` binding the parent passes in.
struct PlatformPicker: View {
    @Binding var selected: SearchPlatform

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SearchPlatform.allCases) { platform in
                let fg: Color = (selected == platform) ? Theme.chipForeground : .secondary
                Button {
                    selected = platform
                } label: {
                    HStack(spacing: 6) {
                        // Apply foregroundStyle to BOTH the icon and the label
                        // directly — applying it to the HStack alone can leave
                        // the Text rendering at the default primary text color
                        // on macOS Sonoma when a `.font()` modifier follows.
                        Image(systemName: platform.systemImage)
                            .imageScale(.small)
                            .foregroundStyle(fg)
                        Text(platform.title)
                            .font(.callout.weight(selected == platform ? .semibold : .regular))
                            .foregroundStyle(fg)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(selected == platform ? Theme.chipBackground : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }
}
