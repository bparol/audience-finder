import SwiftUI

struct HackerNewsSettingsPane: View {
    @ObservedObject var container: AppContainer
    @State private var username: String = ""
    @State private var saveNote: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hacker News").font(.headline)
                    Text("Public profile data — no auth needed.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(container.hnUsername == nil ? Color.secondary.opacity(0.5) : Color.green)
                        .frame(width: 8, height: 8)
                    Text(container.hnUsername == nil ? "Not set" : "Username set (\(container.hnUsername!))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Username").font(.callout.weight(.medium))
                    HStack {
                        TextField("e.g. pg", text: $username)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled(true)
                        Button("Save") { save() }
                            .disabled(
                                username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                && container.hnUsername == nil
                            )
                    }
                    Text("Used to fetch your recent comments so the app can show 'Your reply' badges under audience quotes. No login required — HN profiles are public.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let note = saveNote {
                        Text(note).font(.caption).foregroundStyle(.green)
                    }
                }

                Text("This platform is used when 'Search engine' is set to Hacker News (native).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onAppear { username = container.hnUsername ?? "" }
    }

    private func save() {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        container.setHNUsername(trimmed.isEmpty ? nil : trimmed)
        saveNote = trimmed.isEmpty ? "Username cleared." : "Saved."
    }
}
