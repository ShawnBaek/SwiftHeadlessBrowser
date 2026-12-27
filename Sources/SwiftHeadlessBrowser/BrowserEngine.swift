import Foundation

/// Turns a request into rendered HTML. Conform to this to stub the browser in tests.
public protocol BrowserEngine: Sendable {
    func load(_ request: PageRequest) async throws -> PageResponse
}

/// When a page counts as ready to read.
public enum WaitCondition: Sendable, Hashable {
    /// The HTML is parsed. Content added by scripts may be missing.
    case domContentLoaded
    /// The page and the resources it names have loaded. Content fetched afterwards may be missing.
    case load
    /// The page has loaded, and no `fetch` or `XMLHttpRequest` has been in flight for 500 ms.
    /// A page that never goes quiet is returned as it stands when the timeout is reached.
    case networkIdle
    /// An element matches the CSS selector. Throws ``BrowserError/timedOut(_:)`` if none appears.
    case selector(String)
    /// The JavaScript expression is truthy. Throws ``BrowserError/timedOut(_:)`` if it never is.
    case script(String)
}

public struct PageRequest: Sendable, Hashable {
    public var url: URL
    public var waitUntil: WaitCondition
    public var timeout: Duration

    public init(url: URL, waitUntil: WaitCondition = .networkIdle, timeout: Duration = .seconds(30)) {
        self.url = url
        self.waitUntil = waitUntil
        self.timeout = timeout
    }
}

public struct PageResponse: Sendable, Hashable {
    /// The final URL, after redirects.
    public var url: URL
    public var statusCode: Int
    /// The document after its scripts ran.
    public var html: String

    public init(url: URL, statusCode: Int = 200, html: String) {
        self.url = url
        self.statusCode = statusCode
        self.html = html
    }
}

public struct BrowserConfiguration: Sendable, Hashable {
    /// Text added to the end of WebKit's own User-Agent, such as `MyApp/1.0`.
    public var applicationName: String?
    /// How many pages may load at once. Others wait their turn.
    public var maxConcurrentPages: Int
    /// What to do in a Linux container that doesn't allow WebKit's sandbox.
    public var sandbox: Sandbox

    public init(applicationName: String? = nil, maxConcurrentPages: Int = 4, sandbox: Sandbox = .automatic) {
        self.applicationName = applicationName
        self.maxConcurrentPages = maxConcurrentPages
        self.sandbox = sandbox
    }

    /// WebKit runs pages in a sandbox, so that a page that exploits a bug in WebKit can't reach
    /// the rest of the system. On Apple platforms it is always on, and this has no effect.
    public enum Sandbox: Sendable, Hashable {
        /// Uses the sandbox wherever Linux allows it. Most containers don't, and there the
        /// container is the only boundary: pages run without the sandbox, after a warning on
        /// standard error. Outside a container, ``BrowserError/sandboxUnavailable(_:)`` is thrown.
        case automatic
        /// Never runs a page without the sandbox. Throws ``BrowserError/sandboxUnavailable(_:)``.
        case required
    }
}
