import Foundation

/// Builds the `URLSession` used by AudienceFinder's outbound HTTP. If an
/// `HTTPS_PROXY` (or `HTTP_PROXY`) environment variable is set, the session
/// routes through that proxy — useful for inspecting traffic in Charles or
/// mitmproxy without flipping the macOS system proxy. If no var is set,
/// returns `URLSession.shared`.
///
/// Enable Charles for this app only:
///  1. Edit the Xcode scheme (Product → Scheme → Edit Scheme…).
///  2. Run → Arguments → Environment Variables, add:
///         HTTPS_PROXY = http://127.0.0.1:8888
///  3. In Keychain Access, install + trust Charles' root CA for SSL.
///     Without trust, HTTPS will fail certificate validation.
///  4. Restart the app from Xcode.
enum ProxyConfig {
    static func makeSession() -> URLSession {
        let env = ProcessInfo.processInfo.environment
        let raw = env["HTTPS_PROXY"]
            ?? env["https_proxy"]
            ?? env["HTTP_PROXY"]
            ?? env["http_proxy"]
        guard let raw, !raw.isEmpty,
              let url = URL(string: raw),
              let host = url.host,
              let port = url.port else {
            AppLog.app.info("ProxyConfig: no proxy env var — using URLSession.shared")
            return .shared
        }

        AppLog.app.info("ProxyConfig: routing app traffic through \(host, privacy: .public):\(port, privacy: .public)")
        let config = URLSessionConfiguration.default
        config.connectionProxyDictionary = [
            kCFNetworkProxiesHTTPSEnable as String: true,
            kCFNetworkProxiesHTTPSProxy  as String: host,
            kCFNetworkProxiesHTTPSPort   as String: port,
            kCFNetworkProxiesHTTPEnable  as String: true,
            kCFNetworkProxiesHTTPProxy   as String: host,
            kCFNetworkProxiesHTTPPort    as String: port
        ]
        return URLSession(configuration: config)
    }
}
