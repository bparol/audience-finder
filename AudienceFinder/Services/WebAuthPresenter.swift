import Foundation
import AppKit
import AuthenticationServices

/// Wraps `ASWebAuthenticationSession` for async/await use. Opens a browser
/// overlay, lets the user log in to the OAuth provider, and resolves with the
/// callback URL once the provider redirects back to the registered scheme.
@MainActor
final class WebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? ASPresentationAnchor()
    }

    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { url, error in
                if let url {
                    cont.resume(returning: url)
                } else if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume(throwing: RedditOAuthError.network(detail: "no URL and no error from web auth"))
                }
            }
            session.presentationContextProvider = self
            // Keep cookies isolated from the user's Safari profile.
            session.prefersEphemeralWebBrowserSession = true
            session.start()
        }
    }
}
