import Foundation

/// Loads web pages, runs their JavaScript, and returns the resulting HTML.
///
/// ```swift
/// let browser = HeadlessBrowser()
/// let page = try await browser.open(URL(string: "https://example.com")!)
/// print(page.title, try page.select("a").map(\.text))
/// ```
///
/// Create one browser and share it. It is safe to use from many tasks at once:
/// pages share no cookies or storage, and at most
/// ``BrowserConfiguration/maxConcurrentPages`` load at the same time.
public final class HeadlessBrowser: Sendable {
    public let engine: any BrowserEngine
    private let slots: AsyncSemaphore

    /// Creates a browser on an engine you supply, such as a stub in your tests.
    public init(engine: any BrowserEngine, maxConcurrentPages: Int = 4) {
        self.engine = engine
        self.slots = AsyncSemaphore(count: max(1, maxConcurrentPages))
    }

    #if canImport(WebKit) || canImport(WPEView)
    /// Creates a browser that uses WebKit.
    public convenience init(configuration: BrowserConfiguration = BrowserConfiguration()) {
        self.init(
            engine: WebKitEngine(applicationName: configuration.applicationName, sandbox: configuration.sandbox),
            maxConcurrentPages: configuration.maxConcurrentPages
        )
    }
    #endif

    /// Opens a page and returns it once `condition` is met.
    ///
    /// An HTTP error such as 404 does not throw; check ``HTMLPage/statusCode``.
    /// Cancelling the calling task stops the page.
    ///
    /// - Parameters:
    ///   - url: An `http` or `https` URL.
    ///   - condition: When the page counts as ready. Prefer ``WaitCondition/selector(_:)``
    ///     when you know which element you need.
    ///   - timeout: The longest time to spend on the page, not counting time spent
    ///     waiting for a free slot.
    /// - Throws: ``BrowserError``, or `CancellationError` when the task is cancelled.
    public func open(
        _ url: URL,
        waitUntil condition: WaitCondition = .networkIdle,
        timeout: Duration = .seconds(30)
    ) async throws -> HTMLPage {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else {
            throw BrowserError.invalidURL(url)
        }
        try await slots.acquire()
        let response: PageResponse
        do {
            response = try await engine.load(PageRequest(url: url, waitUntil: condition, timeout: timeout))
        } catch {
            await slots.release()
            throw error
        }
        await slots.release()
        return try HTMLPage(response: response)
    }
}
