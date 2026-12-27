#if canImport(WebKit) || canImport(WPEView)
import Foundation

/// Loads pages in WebKit, without a window: `WKWebView` on Apple platforms, WPE on Linux.
///
/// `WKWebView` needs the main thread to be free, as it is in an app and in a server with an
/// async `main`. On Linux, WebKit gets a thread of its own.
public struct WebKitEngine: BrowserEngine {
    private let applicationName: String?
    private let sandbox: BrowserConfiguration.Sandbox

    public init(applicationName: String? = nil, sandbox: BrowserConfiguration.Sandbox = .automatic) {
        self.applicationName = applicationName
        self.sandbox = sandbox
    }

    public func load(_ request: PageRequest) async throws -> PageResponse {
        #if os(Linux)
        switch LinuxSandbox.status {
        case .on: break
        case .off(let reason) where sandbox == .automatic: LinuxSandbox.warnOnce(reason)
        case .off(let reason), .unavailable(let reason): throw BrowserError.sandboxUnavailable(reason)
        }
        #else
        guard await Self.mainThreadResponds(within: request.timeout) else {
            throw BrowserError.mainThreadBlocked
        }
        #endif
        let load = await PageLoad(request: request, applicationName: applicationName)
        return try await withTaskCancellationHandler {
            try await load.response()
        } onCancel: {
            Task { @WebKitActor in load.finish(.failure(CancellationError())) }
        }
    }

    #if !os(Linux)
    /// The page's own deadline also runs on the main thread, so it can't notice this.
    private static func mainThreadResponds(within timeout: Duration) async -> Bool {
        let (answers, answer) = AsyncStream.makeStream(of: Bool.self)
        DispatchQueue.main.async { answer.yield(true) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout / .seconds(1)) { answer.yield(false) }
        // Ends without an answer when the task is cancelled; `load` then reports that.
        return await answers.first { _ in true } ?? true
    }
    #endif
}

/// What ``PageLoad`` hears from the platform's web view.
enum WebViewEvent: Sendable {
    /// The page's own response arrived.
    case responded(statusCode: Int)
    /// The new document replaced the previous one, so scripts can run in it.
    case committed
    case failed(reason: String)
    case timedOut
    case crashed
}

/// One page, from request to HTML. Whatever happens first ends it: the page is ready,
/// it fails, the time runs out, or the task is cancelled.
@WebKitActor
private final class PageLoad {
    private let request: PageRequest
    private let script: String
    private let webView: WebView
    private var continuation: CheckedContinuation<PageResponse, any Error>?
    private var result: Result<PageResponse, any Error>?
    private var statusCode = 0
    private var polling: Task<Void, Never>?
    private var deadline: Task<Void, Never>?

    init(request: PageRequest, applicationName: String?) {
        self.request = request
        script = PageScript.htmlWhenReady(request.waitUntil)
        webView = WebView(applicationName: applicationName, setupScript: PageScript.setup)
    }

    func response() async throws -> PageResponse {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<PageResponse, any Error>) in
            // Cancelled before it began.
            if let result { return continuation.resume(with: result) }
            self.continuation = continuation
            webView.onEvent = { [weak self] in self?.handle($0) }
            webView.load(request.url, timeout: request.timeout)
            deadline = Task { [weak self, timeout = request.timeout] in
                guard (try? await Task.sleep(for: timeout)) != nil else { return }
                await self?.timeOut()
            }
        }
    }

    func finish(_ result: Result<PageResponse, any Error>) {
        guard self.result == nil else { return }
        self.result = result
        polling?.cancel()
        deadline?.cancel()
        webView.close()
        continuation?.resume(with: result)
        continuation = nil
    }

    private func fail(_ error: BrowserError) {
        finish(.failure(error))
    }

    private func succeed(html: String) {
        guard result == nil else { return }
        finish(.success(PageResponse(url: webView.url ?? request.url, statusCode: statusCode, html: html)))
    }

    private func handle(_ event: WebViewEvent) {
        switch event {
        case .responded(let statusCode): self.statusCode = statusCode
        case .committed: startPolling()
        case .failed(let reason): fail(.navigationFailed(request.url, reason: reason))
        case .timedOut: fail(.timedOut(request.url))
        case .crashed: fail(.engineCrashed(request.url))
        }
    }

    private func startPolling() {
        guard polling == nil, result == nil else { return }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func poll() {
        webView.evaluate(script) { [weak self] html in
            guard let self, let html, !html.isEmpty else { return }
            if html == PageScript.invalidSelector, case .selector(let selector) = request.waitUntil {
                fail(.invalidSelector(selector))
            } else {
                succeed(html: html)
            }
        }
    }

    private func timeOut() async {
        if request.waitUntil == .networkIdle, polling != nil {
            webView.evaluate(PageScript.html) { [weak self] html in
                if let html { self?.succeed(html: html) }
            }
            // A script that never returns also keeps the page from being read.
            try? await Task.sleep(for: .seconds(2))
        }
        fail(.timedOut(request.url))
    }
}
#endif
