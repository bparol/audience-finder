import SwiftUI
import WebKit

/// macOS Settings window content. Reached via the menu bar
/// (AudienceFinder → Settings…) or `Cmd+,`. Anything in the app can also
/// open it programmatically via `@Environment(\.openSettings)`.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            ConnectionsSettingsView()
                .tabItem { Label("Connections", systemImage: "link") }
        }
        .frame(width: 640, height: 440)
    }
}

// MARK: - General

private struct GeneralSettingsView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "gearshape")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
            Text("General settings — TODO")
                .font(.title3)
                .fontWeight(.medium)
            Text("Nothing here yet. App-level preferences (appearance, defaults, etc.) land in a future plan.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Connections

private enum ConnectionKind: String, CaseIterable, Identifiable, Hashable {
    case reddit
    case hackerNews
    case claude

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reddit: return "Reddit"
        case .hackerNews: return "Hacker News"
        case .claude: return "Claude"
        }
    }

    var systemImage: String {
        switch self {
        case .reddit: return "bubble.left.and.bubble.right"
        case .hackerNews: return "newspaper"
        case .claude: return "sparkles"
        }
    }
}

private struct ConnectionsSettingsView: View {
    @Environment(\.appContainer) private var container: AppContainer?
    @State private var selected: ConnectionKind = .reddit

    var body: some View {
        HStack(spacing: 0) {
            List(ConnectionKind.allCases, selection: $selected) { kind in
                Label(kind.title, systemImage: kind.systemImage)
                    .tag(kind)
            }
            .listStyle(.sidebar)
            .frame(width: 160)

            Divider()

            detailPane
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        if let container {
            switch selected {
            case .reddit: RedditSettingsPane(auth: container.redditAuth, cookieJar: container.cookieJar, container: container)
            case .hackerNews: HackerNewsSettingsPane(container: container)
            case .claude: ClaudeSettingsPane(container: container)
            }
        } else {
            ProgressView()
        }
    }
}

// MARK: - Reddit pane

private struct RedditSettingsPane: View {
    @ObservedObject var auth: RedditAuthService
    @ObservedObject var cookieJar: RedditCookieJar
    var container: AppContainer
    @State private var clientIDInput: String = ""
    @State private var usernameInput: String = ""
    @State private var showSignInSheet: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // MARK: Session-cookie sign-in
                Text("Reddit sign-in (session)").font(.headline)
                Text("Sign in via your browser so AudienceFinder can read authenticated Reddit content — especially your own recently-posted comments, which Reddit's CDN excludes from unauthenticated snapshots.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                cookieStatusRow

                HStack(spacing: 10) {
                    Button("Sign in to Reddit…") {
                        showSignInSheet = true
                    }
                    if cookieJar.hasCookies {
                        Button("Sign out", role: .destructive) {
                            cookieJar.clear()
                            // Also clear WKWebView's persistent cookie store
                            // so the next sign-in opens a fresh login page.
                            WKWebsiteDataStore.default().removeData(
                                ofTypes: [WKWebsiteDataTypeCookies],
                                modifiedSince: .distantPast,
                                completionHandler: {}
                            )
                        }
                    }
                }

                Divider().padding(.vertical, 6)

                Text("Reddit account").font(.headline)
                Text("Sign in to post comments from AudienceFinder. Search itself works without an account — Reddit's public JSON endpoints don't need auth.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                statusRow

                Divider().padding(.vertical, 4)

                manualUsernameSection

                Divider().padding(.vertical, 4)

                clientIDSection

                actionRow

                if let err = auth.lastError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            clientIDInput = auth.clientID
            usernameInput = auth.manualUsername
        }
        .sheet(isPresented: $showSignInSheet) {
            RedditSignInSheet(cookieJar: cookieJar)
        }
    }

    private var cookieStatusRow: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(cookieJar.hasCookies ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 8, height: 8)
            if cookieJar.hasCookies {
                Text("Signed in")
                    .font(.callout)
                if let ts = cookieJar.savedAt {
                    Text("· Captured \(ts.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Not signed in")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var manualUsernameSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Reddit username (for reply detection)").font(.callout.weight(.medium))
            Text("Used to detect threads you've already replied to (no auth needed — fetches your public comments). Leave blank to skip this feature.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("e.g. yourhandle (without u/)", text: $usernameInput)
                    .textFieldStyle(.roundedBorder)
                Button("Save") {
                    try? auth.setManualUsername(usernameInput)
                }
                .disabled(usernameInput.trimmingCharacters(in: .whitespacesAndNewlines) == auth.manualUsername)
            }
        }
    }

    private var statusRow: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(auth.isAuthenticated ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            if auth.isAuthenticated, let u = auth.username {
                Text("Signed in as u/\(u)").font(.callout)
            } else if auth.isAuthenticated {
                Text("Signed in").font(.callout)
            } else {
                Text("Not signed in").font(.callout)
            }
        }
    }

    private var clientIDSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Reddit client ID").font(.callout.weight(.medium))
            Text("Create an *installed app* at [reddit.com/prefs/apps](https://www.reddit.com/prefs/apps) with redirect URI `audiencefinder://oauth/reddit`. Copy the client ID (under the app name) and paste it here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("e.g. 9aB-XxxxxxxxxxxxxQ", text: $clientIDInput)
                    .textFieldStyle(.roundedBorder)
                    .disabled(auth.isAuthenticated)
                Button("Save") {
                    do { try auth.setClientID(clientIDInput) } catch {
                        // surfacing via auth.lastError isn't wired for this path; keep silent on success
                    }
                }
                .disabled(clientIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                          || clientIDInput == auth.clientID
                          || auth.isAuthenticated)
            }
        }
    }

    private var actionRow: some View {
        HStack {
            if auth.isAuthenticated {
                Button("Sign out", role: .destructive) { auth.signOut() }
            } else {
                Button {
                    Task { await auth.signIn() }
                } label: {
                    if auth.isSigningIn {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Signing in…")
                        }
                    } else {
                        Text("Sign in with Reddit…")
                    }
                }
                .disabled(auth.clientID.isEmpty || auth.isSigningIn)
                .help(auth.clientID.isEmpty ? "Paste your Reddit client ID first." : "Opens Reddit in a browser overlay.")
            }
            Spacer()
        }
    }

}

// MARK: - Claude pane

private struct ClaudeSettingsPane: View {
    @ObservedObject var container: AppContainer
    @State private var newKey: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Claude API key").font(.headline)
            Text("Used for Problem/Solution/Topics drafting and the search quote filter. Stored in macOS Keychain.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Circle()
                    .fill(container.claudeKeyConfigured ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(container.claudeKeyConfigured ? "Key configured" : "Not configured")
                    .font(.callout)
            }

            SecureField("sk-ant-…", text: $newKey)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Save key") {
                    let key = newKey
                    newKey = ""
                    Task { try? await container.setClaudeAPIKey(key) }
                }
                .disabled(newKey.isEmpty)
                Spacer()
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
