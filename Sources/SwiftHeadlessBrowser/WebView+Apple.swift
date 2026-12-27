#if canImport(WebKit)
import WebKit

typealias WebKitActor = MainActor

@MainActor
final class WebView: NSObject, WKNavigationDelegate {
    var onEvent: ((WebViewEvent) -> Void)?
    private let webView: WKWebView

    init(applicationName: String?, setupScript: String) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        if let applicationName { configuration.applicationNameForUserAgent = applicationName }
        configuration.userContentController.addUserScript(
            WKUserScript(source: setupScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 800), configuration: configuration)
        super.init()
        webView.navigationDelegate = self
    }

    var url: URL? { webView.url }

    func load(_ url: URL, timeout: Duration) {
        webView.load(URLRequest(url: url, timeoutInterval: timeout / .seconds(1)))
    }

    /// Passes `nil` when the script fails or doesn't return a string.
    func evaluate(_ script: String, completion: @escaping @MainActor (String?) -> Void) {
        webView.evaluateJavaScript(script) { result, _ in completion(result as? String) }
    }

    func close() {
        onEvent = nil
        webView.navigationDelegate = nil
        webView.stopLoading()
    }

    // MARK: WKNavigationDelegate

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        guard navigationResponse.isForMainFrame else { return .allow }
        guard navigationResponse.canShowMIMEType else {
            let type = navigationResponse.response.mimeType ?? "an unknown type"
            onEvent?(.failed(reason: "The server sent \(type), which is not a page."))
            return .cancel
        }
        onEvent?(.responded(statusCode: (navigationResponse.response as? HTTPURLResponse)?.statusCode ?? 0))
        return .allow
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        onEvent?(.committed)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        failed(error)
    }

    private func failed(_ error: any Error) {
        switch (error as? URLError)?.code {
        case .cancelled: break  // The page went somewhere else before it finished.
        case .timedOut: onEvent?(.timedOut)
        default: onEvent?(.failed(reason: error.localizedDescription))
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onEvent?(.crashed)
    }
}
#endif
