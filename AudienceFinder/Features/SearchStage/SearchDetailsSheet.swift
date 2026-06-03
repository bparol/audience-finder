import SwiftUI

/// Modal sheet opened from SearchTabView's "See Details" button. Renders the
/// most recent wire-level capture (Reddit + LLM) for the active search run.
struct SearchDetailsSheet: View {
    let capture: WireRunCapture
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                SearchDetailsTree(capture: capture)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(minWidth: 960, idealWidth: 1024, minHeight: 720, idealHeight: 820)
    }
}
