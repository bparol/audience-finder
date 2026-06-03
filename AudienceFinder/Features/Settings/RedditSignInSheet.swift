import SwiftUI
import WebKit

/// Sheet that hosts a `WKWebView` for in-app Reddit sign-in via session
/// cookies. Presented from `RedditSettingsPane`; dismissed automatically once
/// login is detected. Detection requires the `reddit_session` cookie AND
/// the page to have navigated away from `/login` — Reddit sets `token_v2`
/// for anonymous visitors too, so testing for it alone would auto-close
/// the sheet before the user has a chance to type credentials.
struct RedditSignInSheet: View {
    @ObservedObject var cookieJar: RedditCookieJar
    @Environment(\.dismiss) private var dismiss
    @State private var statusMessage: String = "Loading reddit.com login…"
    @State private var isCapturing: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Title bar
            HStack {
                Text("Sign in to Reddit")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            // WKWebView
            RedditWebView(
                cookieJar: cookieJar,
                onCapture: { count in
                    statusMessage = "Captured \(count) cookies — signed in."
                    isCapturing = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { dismiss() }
                },
                onStatus: { msg in
                    statusMessage = msg
                }
            )
            .frame(minWidth: 720, idealWidth: 900, minHeight: 600, idealHeight: 720)

            Divider()

            // Status bar
            HStack {
                if isCapturing {
                    ProgressView().controlSize(.small)
                }
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .frame(minWidth: 720, minHeight: 640)
    }
}

// MARK: - NSViewRepresentable wrapper

private struct RedditWebView: NSViewRepresentable {
    let cookieJar: RedditCookieJar
    let onCapture: (Int) -> Void
    let onStatus: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(cookieJar: cookieJar, onCapture: onCapture, onStatus: onStatus)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Use the default persistent store so successive sign-in attempts
        // remember partial state (e.g., dismissing mid-2FA and re-opening).
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        context.coordinator.attach(view)
        if let url = URL(string: "https://old.reddit.com/login") {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    // MARK: Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate {
        let cookieJar: RedditCookieJar
        let onCapture: (Int) -> Void
        let onStatus: (String) -> Void
        weak var webView: WKWebView?
        private var captured = false

        init(cookieJar: RedditCookieJar,
             onCapture: @escaping (Int) -> Void,
             onStatus: @escaping (String) -> Void) {
            self.cookieJar = cookieJar
            self.onCapture = onCapture
            self.onStatus = onStatus
        }

        func attach(_ view: WKWebView) {
            self.webView = view
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !captured else { return }
            checkForLoginCompletion(in: webView)
        }

        func webView(_ webView: WKWebView,
                     didStartProvisionalNavigation navigation: WKNavigation!) {
            onStatus("Loading \(webView.url?.host ?? "reddit.com")…")
        }

        // MARK: - Private

        private func checkForLoginCompletion(in webView: WKWebView) {
            // Reddit redirects away from /login after successful auth — usually
            // to the user's home feed or the page they were viewing. As long
            // as the path still contains "login" / "register", treat this as
            // pre-login and wait. This avoids the edge case where Reddit's
            // login page itself sets cookies that look enough like a session
            // (token_v2 for anonymous browsing, csv, edgebucket, loid, …).
            let path = webView.url?.path.lowercased() ?? ""
            let stillOnLoginPage = path.contains("login") || path.contains("register")

            let store = webView.configuration.websiteDataStore.httpCookieStore
            store.getAllCookies { [weak self] cookies in
                guard let self, !self.captured else { return }

                let reddit = cookies.filter {
                    $0.domain == "reddit.com"
                        || $0.domain == ".reddit.com"
                        || $0.domain.hasSuffix(".reddit.com")
                }

                // `reddit_session` is the post-login session cookie. `token_v2`
                // is also set for anonymous visitors so we don't treat it as
                // a sign-in signal on its own.
                let hasSession = reddit.contains { $0.name == "reddit_session" }

                guard hasSession, !stillOnLoginPage else {
                    self.onStatus(stillOnLoginPage
                                  ? "Sign in below to continue…"
                                  : "Waiting for sign-in…")
                    return
                }

                self.captured = true
                let header = reddit
                    .map { "\($0.name)=\($0.value)" }
                    .joined(separator: "; ")

                do {
                    try self.cookieJar.save(cookieHeader: header)
                    self.onStatus("Captured \(reddit.count) cookies — signed in.")
                    self.onCapture(reddit.count)
                } catch {
                    self.onStatus("Failed to save cookies: \(error.localizedDescription)")
                }
            }
        }
    }
}
