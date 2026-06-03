import Foundation

/// Reddit OAuth code-flow + credential storage. The user supplies a `client_id`
/// once (created at https://www.reddit.com/prefs/apps as an "installed app"
/// with redirect URI `audiencefinder://oauth/reddit`). Sign-in opens an
/// `ASWebAuthenticationSession`, exchanges the returned code for an access
/// token + refresh token, fetches the username, and persists everything in
/// Keychain.
@MainActor
final class RedditAuthService: ObservableObject {
    static let clientIDAccount = "reddit-client-id"
    static let credentialsAccount = "reddit-credentials"
    static let manualUsernameAccount = "reddit-manual-username"
    static let redirectURI = "audiencefinder://oauth/reddit"
    static let callbackScheme = "audiencefinder"
    static let userAgent = "AudienceFinder/0.1 (macOS)"

    @Published private(set) var isAuthenticated: Bool = false
    /// Username from OAuth `/me` if signed in, otherwise the manual handle the
    /// user typed in Settings (used for the public-JSON reply-detection flow).
    @Published private(set) var username: String?
    @Published private(set) var manualUsername: String = ""
    @Published private(set) var clientID: String = ""
    @Published private(set) var lastError: String?
    @Published private(set) var isSigningIn: Bool = false

    /// What the rest of the app should use for reply detection. Prefers the
    /// OAuth-derived username (verified), falls back to the manual handle.
    var effectiveUsername: String? {
        if let u = username, !u.isEmpty { return u }
        let trimmed = manualUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private let secrets: SecretsStore
    private let session: URLSession
    private let presenter: WebAuthPresenter

    init(secrets: SecretsStore, session: URLSession) {
        self.secrets = secrets
        self.session = session
        self.presenter = WebAuthPresenter()
        refresh()
    }

    /// Reads client_id + credentials from SecretsStore and updates published state.
    func refresh() {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            isAuthenticated = false
            return
        }
        clientID = secrets.value(forKey: Self.clientIDAccount) ?? ""
        manualUsername = secrets.value(forKey: Self.manualUsernameAccount) ?? ""
        if let json = secrets.value(forKey: Self.credentialsAccount),
           let data = json.data(using: .utf8),
           let creds = try? JSONDecoder.iso.decode(RedditAuthCredentials.self, from: data) {
            isAuthenticated = true
            username = creds.username
        } else {
            isAuthenticated = false
            username = nil
        }
    }

    /// Stores the user-provided Reddit client_id in SecretsStore.
    func setClientID(_ id: String) throws {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        try secrets.setValue(trimmed, forKey: Self.clientIDAccount)
        clientID = trimmed
    }

    /// Stores the user's Reddit handle for the no-OAuth reply detection flow.
    /// Strips any `u/` prefix the user might paste.
    func setManualUsername(_ handle: String) throws {
        var trimmed = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("u/") { trimmed = String(trimmed.dropFirst(2)) }
        try secrets.setValue(trimmed, forKey: Self.manualUsernameAccount)
        manualUsername = trimmed
    }

    /// Runs the full Reddit OAuth code flow. On success, credentials + username
    /// are persisted and `isAuthenticated` flips to true.
    func signIn() async {
        guard !clientID.isEmpty else {
            lastError = RedditOAuthError.missingClientID.errorDescription
            return
        }
        lastError = nil
        isSigningIn = true
        defer { isSigningIn = false }

        let state = UUID().uuidString
        guard let authURL = Self.authorizationURL(clientID: clientID, state: state) else {
            lastError = "Could not compose Reddit authorization URL."
            return
        }

        do {
            AppLog.app.info("RedditAuth: opening web auth session")
            let callback = try await presenter.authenticate(url: authURL, callbackScheme: Self.callbackScheme)

            guard let (code, returnedState) = Self.parseCallback(callback) else {
                throw RedditOAuthError.missingCode
            }
            guard returnedState == state else {
                throw RedditOAuthError.stateMismatch
            }

            AppLog.app.info("RedditAuth: exchanging code for tokens")
            var creds = try await exchangeCode(code)
            do {
                creds.username = try await fetchUsername(accessToken: creds.accessToken)
            } catch {
                AppLog.app.error("RedditAuth: /me failed (continuing without username): \(error.localizedDescription, privacy: .public)")
            }

            try persist(creds)
            isAuthenticated = true
            username = creds.username
            AppLog.app.info("RedditAuth: signed in as u/\(creds.username ?? "?", privacy: .public)")
        } catch let err as ASWebAuthErrorAlias {
            lastError = RedditOAuthError.userCancelled.errorDescription
            AppLog.app.error("RedditAuth: web auth cancelled or failed: \(err.localizedDescription, privacy: .public)")
        } catch {
            lastError = error.localizedDescription
            AppLog.app.error("RedditAuth: sign-in failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func signOut() {
        try? secrets.removeValue(forKey: Self.credentialsAccount)
        isAuthenticated = false
        username = nil
        AppLog.app.info("RedditAuth: signed out")
    }

    // MARK: - HTTP

    private func exchangeCode(_ code: String) async throws -> RedditAuthCredentials {
        var req = URLRequest(url: URL(string: "https://www.reddit.com/api/v1/access_token")!)
        req.httpMethod = "POST"
        req.setValue(Self.basicAuthHeader(clientID: clientID), forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let form = [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI
        ]
        req.httpBody = Self.formEncode(form).data(using: .utf8)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw RedditOAuthError.tokenExchange(detail: "HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1) \(body.prefix(200))")
        }

        struct TokenResponse: Decodable {
            let access_token: String
            let refresh_token: String?
            let expires_in: Int
            let scope: String
            let token_type: String
        }
        do {
            let tok = try JSONDecoder().decode(TokenResponse.self, from: data)
            return RedditAuthCredentials(
                accessToken: tok.access_token,
                refreshToken: tok.refresh_token,
                expiresAt: Date(timeIntervalSinceNow: TimeInterval(tok.expires_in)),
                scope: tok.scope,
                username: nil
            )
        } catch {
            throw RedditOAuthError.tokenExchange(detail: "decode: \(error.localizedDescription)")
        }
    }

    private func fetchUsername(accessToken: String) async throws -> String {
        var req = URLRequest(url: URL(string: "https://oauth.reddit.com/api/v1/me")!)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw RedditOAuthError.meLookup(detail: "HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1) \(body.prefix(200))")
        }
        struct Me: Decodable { let name: String }
        do {
            return try JSONDecoder().decode(Me.self, from: data).name
        } catch {
            throw RedditOAuthError.meLookup(detail: "decode: \(error.localizedDescription)")
        }
    }

    private func persist(_ creds: RedditAuthCredentials) throws {
        let data = try JSONEncoder.iso.encode(creds)
        guard let json = String(data: data, encoding: .utf8) else {
            throw RedditOAuthError.tokenExchange(detail: "could not serialise credentials")
        }
        try secrets.setValue(json, forKey: Self.credentialsAccount)
    }

    // MARK: - Static helpers

    static func authorizationURL(clientID: String, state: String) -> URL? {
        var components = URLComponents(string: "https://www.reddit.com/api/v1/authorize")
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "duration", value: "permanent"),
            URLQueryItem(name: "scope", value: "identity submit")
        ]
        return components?.url
    }

    /// Returns (code, state) from the OAuth callback URL, or nil if missing/in error.
    static func parseCallback(_ url: URL) -> (code: String, state: String)? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else { return nil }
        let dict = Dictionary(uniqueKeysWithValues: items.compactMap { item -> (String, String)? in
            guard let value = item.value else { return nil }
            return (item.name, value)
        })
        if let error = dict["error"] {
            AppLog.app.error("RedditAuth: callback error=\(error, privacy: .public)")
            return nil
        }
        guard let code = dict["code"], let state = dict["state"] else { return nil }
        return (code, state)
    }

    static func basicAuthHeader(clientID: String) -> String {
        // Installed apps have no client secret — the password is empty.
        let raw = "\(clientID):"
        let encoded = Data(raw.utf8).base64EncodedString()
        return "Basic \(encoded)"
    }

    static func formEncode(_ params: [String: String]) -> String {
        params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }
}

// MARK: - ASWebAuth error alias

import AuthenticationServices

/// Disambiguate from `RedditOAuthError`. ASWebAuthenticationSession emits
/// `ASWebAuthenticationSessionError` with `.canceledLogin` when the user closes
/// the browser; we catch this specifically to report "cancelled".
typealias ASWebAuthErrorAlias = ASWebAuthenticationSessionError

// MARK: - JSONEncoder/Decoder iso helpers

private extension JSONDecoder {
    static var iso: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

private extension JSONEncoder {
    static var iso: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }
}
