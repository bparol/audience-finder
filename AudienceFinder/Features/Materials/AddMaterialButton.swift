import SwiftUI
import AppKit

struct AddMaterialButton: View {
    let onPicked: ([URL]) -> Void
    let isEnabled: Bool

    var body: some View {
        Button {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = true
            panel.allowsMultipleSelection = true
            if panel.runModal() == .OK {
                onPicked(panel.urls)
            }
        } label: {
            Label("Add Material", systemImage: "plus")
        }
        .disabled(!isEnabled)
    }
}
