import Foundation

public enum BrowserError: Error, Sendable, Hashable {
    /// The URL is not `http` or `https`, or has no host.
    case invalidURL(URL)
    /// The page did not respond, or its wait condition was not met, in time.
    case timedOut(URL)
    /// The page could not be reached or shown.
    case navigationFailed(URL, reason: String)
    /// The CSS selector could not be parsed.
    case invalidSelector(String)
    /// The process that renders the page crashed.
    case engineCrashed(URL)
    /// Linux only: WebKit isn't allowed to create the sandbox it runs pages in, and either this
    /// isn't a container or the configuration asks for ``BrowserConfiguration/Sandbox/required``.
    case sandboxUnavailable(String)
    /// Apple platforms only: the main thread, which `WKWebView` needs, stayed busy for the
    /// whole timeout. A server must not block it, as Vapor's synchronous `app.run()` does.
    case mainThreadBlocked
}

extension BrowserError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url): "Not an http or https URL: \(url)"
        case .timedOut(let url): "Timed out loading \(url)"
        case .navigationFailed(let url, let reason): "Could not load \(url): \(reason)"
        case .invalidSelector(let selector): "Invalid CSS selector: \(selector)"
        case .engineCrashed(let url): "WebKit crashed while loading \(url)"
        case .sandboxUnavailable(let reason):
            "WebKit can't create its sandbox (\(reason)). Allow user namespaces, or run in a container."
        case .mainThreadBlocked:
            "WKWebView needs the main thread, which is blocked. Start the server from an async main."
        }
    }
}
