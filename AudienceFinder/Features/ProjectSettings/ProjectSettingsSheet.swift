import SwiftUI

/// Project-level settings opened as a sheet from the gear button in
/// ProjectInfoHeader. Mirrors the macOS Settings window shape: centered
/// TabView at the top, per-tab content underneath, Done button bottom-right.
struct ProjectSettingsSheet: View {
    let project: ProjectRecord
    let container: AppContainer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                ProjectGeneralSettingsView()
                    .tabItem { Label("General", systemImage: "gearshape") }

                ProjectPhrasesSettingsView(projectID: project.id)
                    .tabItem { Label("Phrases", systemImage: "text.bubble") }

                ProjectLLMSettingsView(projectID: project.id, container: container)
                    .tabItem { Label("LLM", systemImage: "slider.horizontal.3") }
            }
            .padding(.top, 8)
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
        .frame(width: 640, height: 460)
    }
}

// MARK: - General (placeholder)

private struct ProjectGeneralSettingsView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "gearshape")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
            Text("Project settings — TBD")
                .font(.title3)
                .fontWeight(.medium)
            Text("Project-level general preferences land here later.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }
}

// MARK: - Phrases

private struct ProjectPhrasesSettingsView: View {
    let projectID: UUID
    @StateObject private var store: ProjectPhrasesStore
    @State private var newText: String = ""

    init(projectID: UUID) {
        self.projectID = projectID
        _store = StateObject(wrappedValue: ProjectPhrasesStore(projectID: projectID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Phrases").font(.headline)
                Text("Project-scoped phrases. Platform-agnostic — not tied to any social network. Richer integration will come later.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                TextField("Add a phrase…", text: $newText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addPhrase() }
                Button("Add") { addPhrase() }
                    .disabled(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: [])
            }

            if store.phrases.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("No phrases yet")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(store.phrases) { phrase in
                            row(phrase)
                        }
                    }
                    .padding(.bottom, 4)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func row(_ phrase: ProjectPhrase) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(phrase.text)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(phrase.createdAt, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            Button {
                store.delete(id: phrase.id)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Delete phrase")
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Theme.subtle, in: RoundedRectangle(cornerRadius: Theme.cornerRadiusS))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadiusS)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        )
    }

    private func addPhrase() {
        let text = newText
        newText = ""
        store.add(text)
    }
}
