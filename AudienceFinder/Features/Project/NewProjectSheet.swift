import SwiftUI
import AppKit

@MainActor
struct NewProjectSheet: View {
    let container: AppContainer
    let onCreated: (ProjectRecord) -> Void
    let onCancel: () -> Void

    @State private var name: String = ""
    @State private var description: String = ""
    @State private var directories: [URL] = []
    @State private var apiKeyInput: String = ""
    @State private var isWorking = false
    @State private var errorText: String?

    private var needsAPIKey: Bool { !container.claudeKeyConfigured }
    private var canSubmit: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty &&
        (!needsAPIKey || !apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty) &&
        !isWorking
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Project").font(.title2).bold()

            if needsAPIKey {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Anthropic API Key").font(.headline)
                    SecureField("sk-ant-...", text: $apiKeyInput)
                        .textFieldStyle(.roundedBorder)
                    Text("Stored in this Mac's Keychain only — never synced to iCloud.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Divider()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Name").font(.headline)
                TextField("e.g. Cheatah", text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Description (optional)").font(.headline)
                TextEditor(text: $description)
                    .frame(minHeight: 80)
                    .border(Color.secondary.opacity(0.3))
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Materials").font(.headline)
                    Spacer()
                    Button {
                        pickDirectory()
                    } label: {
                        Label("Add Directory…", systemImage: "folder.badge.plus")
                    }
                }
                if directories.isEmpty {
                    Text("No directories attached yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(directories, id: \.self) { url in
                        HStack {
                            Image(systemName: "folder")
                            Text(url.path)
                                .truncationMode(.middle)
                            Spacer()
                            Button(role: .destructive) {
                                directories.removeAll { $0 == url }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain)
                        }
                        .font(.callout)
                    }
                }
            }

            if let errorText {
                Text(errorText)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button {
                    Task { await submit() }
                } label: {
                    if isWorking { ProgressView() } else { Text("Create Project") }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
            }
        }
        .padding(24)
        .frame(minWidth: 520, minHeight: 460)
    }

    private func pickDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            directories.append(contentsOf: panel.urls)
        }
    }

    private func submit() async {
        errorText = nil
        isWorking = true
        defer { isWorking = false }
        do {
            if needsAPIKey {
                try await container.setClaudeAPIKey(apiKeyInput.trimmingCharacters(in: .whitespaces))
            }
            let project = try await container.projectService.createProject(
                name: name.trimmingCharacters(in: .whitespaces),
                description: description.isEmpty ? nil : description,
                materialDirectories: directories
            )
            onCreated(project)
        } catch {
            errorText = error.localizedDescription
        }
    }
}
