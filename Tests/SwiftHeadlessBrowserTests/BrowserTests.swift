import Foundation
import Testing
@testable import SwiftHeadlessBrowser

/// Runs real pages in the platform's real WebKit: `WKWebView` on Apple platforms, WPE on Linux.
@Suite("Browser", .serialized, .timeLimit(.minutes(2)))
struct BrowserTests {
    let browser = HeadlessBrowser()
    let server = try! TestServer { path, request in
        switch path {
        case "/static": .init(body: "<!DOCTYPE html><title>Static</title><h1>Hello</h1>")
        case "/js":
            // The content arrives from a slow request that a timer starts after `load`.
            .init(body: """
                <!DOCTYPE html><title>Loading</title><ul id="list"></ul>
                <script>
                addEventListener('load', () => setTimeout(async () => {
                    const names = await (await fetch('/api')).json();
                    list.innerHTML = names.map(name => `<li><a href="/item/${name}">${name}</a></li>`).join('');
                    document.title = 'Ready';
                    window.isReady = true;
                }, 200));
                </script>
                """)
        case "/xhr":
            .init(body: """
                <p id="out">waiting</p>
                <script>
                const request = new XMLHttpRequest();
                request.onload = () => out.textContent = JSON.parse(request.responseText).join(' ');
                request.open('GET', '/api');
                request.send();
                </script>
                """)
        case "/api": .init(headers: ["Content-Type": "application/json"], body: #"["swift","한글"]"#, delay: 0.8)
        case "/module":
            .init(body: "<div id=app></div><script type=module>import { text } from '/text.js'; app.textContent = text;</script>")
        case "/text.js": .init(headers: ["Content-Type": "text/javascript"], body: "export const text = 'from a module';")
        case "/frames":
            .init(body: "<p id=out>waiting</p><script>requestAnimationFrame(() => out.textContent = 'drawn')</script>")
        case "/polling": .init(body: "<p>Partial</p><script>setInterval(() => fetch('/never'), 100)</script>")
        case "/redirect": .init(status: 302, headers: ["Location": "/static"])
        case "/script-redirect": .init(body: "<script>location.replace('/static')</script>")
        case "/request": .init(headers: ["Content-Type": "text/plain"], body: request)
        case "/cookie": .init(headers: ["Content-Type": "text/plain", "Set-Cookie": "visited=yes; Path=/"], body: request)
        case "/alert": .init(body: "<p id=out></p><script>alert('Hi'); out.textContent = `${confirm('Sure?')} ${prompt('Name?')}`</script>")
        case "/loop": .init(body: "<script>while (true) {}</script>")
        case "/zip": .init(headers: ["Content-Type": "application/zip"], body: "PK")
        case "/never": .init(delay: 20)
        default: .init(status: 404, body: "<h1>Missing</h1>")
        }
    }

    @Test("Reads a static page")
    func staticPage() async throws {
        let page = try await browser.open(server.url("/static"))
        #expect(page.title == "Static")
        #expect(page.statusCode == 200)
        #expect(page.html.lowercased().hasPrefix("<!doctype html>"))
        #expect(try page.select("h1").map(\.text) == ["Hello"])
    }

    @Test(
        "Waits for content that JavaScript fetches after load",
        arguments: [.networkIdle, .selector("#list a"), .script("window.isReady")] as [WaitCondition])
    func javaScriptContent(condition: WaitCondition) async throws {
        let page = try await browser.open(server.url("/js"), waitUntil: condition)
        #expect(page.title == "Ready")
        let links = try page.select("#list a")
        #expect(links.map(\.text) == ["swift", "한글"])
        #expect(links.first?.url("href") == server.url("/item/swift"))
    }

    @Test("Load doesn't wait for later requests")
    func loadIsEarly() async throws {
        let page = try await browser.open(server.url("/js"), waitUntil: .load)
        #expect(page.title == "Loading")
    }

    @Test("Waits for XMLHttpRequest")
    func xmlHttpRequest() async throws {
        let page = try await browser.open(server.url("/xhr"))
        #expect(try page.select("#out").first?.text == "swift 한글")
    }

    @Test("Runs JavaScript modules")
    func modules() async throws {
        let page = try await browser.open(server.url("/module"))
        #expect(try page.select("#app").first?.text == "from a module")
    }

    @Test("A page that never goes quiet is returned at the timeout")
    func neverIdle() async throws {
        let page = try await browser.open(server.url("/polling"), timeout: .seconds(2))
        #expect(try page.select("p").first?.text == "Partial")
    }

    @Test("Reports the final URL", arguments: ["/redirect", "/script-redirect"])
    func redirects(path: String) async throws {
        let page = try await browser.open(server.url(path), waitUntil: .selector("h1"))
        #expect(page.url == server.url("/static"))
        #expect(page.statusCode == 200)
    }

    @Test("An HTTP error is a page, not a thrown error")
    func httpError() async throws {
        let page = try await browser.open(server.url("/missing"))
        #expect(page.statusCode == 404)
        #expect(try page.select("h1").first?.text == "Missing")
    }

    @Test("Adds the application name to WebKit's own User-Agent")
    func userAgent() async throws {
        let named = HeadlessBrowser(configuration: .init(applicationName: "MyApp/1.0"))
        let request = try await named.open(server.url("/request")).select("body").first?.text ?? ""
        #expect(request.contains("AppleWebKit/"))
        #expect(request.contains("MyApp/1.0"))
    }

    @Test(
        "Gives up at the timeout",
        arguments: [
            ("/never", .networkIdle), ("/loop", .networkIdle),
            ("/static", .selector("#nope")), ("/static", .script("window.nope.deeper")),
        ] as [(String, WaitCondition)])
    func timeout(path: String, condition: WaitCondition) async throws {
        let url = server.url(path)
        let start = ContinuousClock.now
        await #expect(throws: BrowserError.timedOut(url)) {
            try await browser.open(url, waitUntil: condition, timeout: .seconds(1))
        }
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test("Reports pages that can't be loaded")
    func failures() async throws {
        await #expect(throws: BrowserError.invalidSelector("a[")) {
            try await browser.open(server.url("/static"), waitUntil: .selector("a["))
        }
        for url in [server.url("/zip"), URL(string: "http://nothing.invalid/")!] {
            let error = await #expect(throws: BrowserError.self) { try await browser.open(url) }
            guard case .navigationFailed(url, _) = error else {
                Issue.record("\(url) gave \(String(describing: error))")
                continue
            }
        }
        for text in ["file:///etc/passwd", "javascript:1", "https:nohost"] {
            let url = URL(string: text)!
            await #expect(throws: BrowserError.invalidURL(url)) { try await browser.open(url) }
        }
    }

    @Test("Cancelling the task stops the page")
    func cancellation() async throws {
        let task = Task { try await browser.open(server.url("/never")) }
        try await Task.sleep(for: .milliseconds(300))
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test("Loads many pages at once")
    func concurrency() async throws {
        let titles = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<12 {
                group.addTask { try await browser.open(server.url("/js")).title }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(titles == Array(repeating: "Ready", count: 12))
    }

    @Test("Runs animation frame callbacks")
    func animationFrames() async throws {
        let page = try await browser.open(server.url("/frames"), waitUntil: .script("out.textContent === 'drawn'"))
        #expect(try page.select("#out").first?.text == "drawn")
    }

    @Test("Pages don't share cookies")
    func cookies() async throws {
        for _ in 0..<2 {
            let request = try await browser.open(server.url("/cookie")).select("body").first?.text ?? ""
            #expect(request.contains("GET /cookie"))
            #expect(!request.contains("visited=yes"))
        }
    }

    @Test("Dialogs are dismissed")
    func dialogs() async throws {
        let page = try await browser.open(server.url("/alert"))
        #expect(try page.select("#out").first?.text == "false null")
    }

    @Test("Code written for 0.1 still works")
    @available(*, deprecated)
    func version01() async throws {
        let browser = try await HeadlessBrowser.create()
        let page: HTMLPage = try await browser.open(server.url("/js")).execute()
        let links: Result<[HTMLLink], ActionError> = page.findElements(.cssSelector("#list a"))
        #expect(try links.get().map(\.href) == ["/item/swift", "/item/한글"])
        let none: Result<[HTMLLink], ActionError> = page.findElements(.id("list"))
        #expect(throws: ActionError.notFound) { try none.get() }
    }

    #if !os(Linux)
    @Test("Says so when the main thread is blocked")
    func blockedMainThread() async throws {
        let blocked = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { blocked.wait() }
        defer { blocked.signal() }
        await #expect(throws: BrowserError.mainThreadBlocked) {
            try await browser.open(server.url("/static"), timeout: .milliseconds(300))
        }
    }
    #endif

    #if os(Linux)
    @Test("Without WebKit's sandbox, only the automatic setting opens pages")
    func sandbox() async throws {
        let strict = HeadlessBrowser(configuration: .init(sandbox: .required))
        if case .off(let reason) = LinuxSandbox.status {
            await #expect(throws: BrowserError.sandboxUnavailable(reason)) {
                try await strict.open(server.url("/static"))
            }
        } else {
            _ = try await strict.open(server.url("/static"))
        }
        _ = try await browser.open(server.url("/static"))
    }

    @Test("A long-running server doesn't collect threads or open files")
    func leaks() async throws {
        func open(_ pages: Int) async throws {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<pages {
                    group.addTask { _ = try await browser.open(server.url("/js"), waitUntil: .selector("li")) }
                }
                try await group.waitForAll()
            }
            try await Task.sleep(for: .seconds(1))
        }
        func count(_ folder: String) throws -> Int {
            try FileManager.default.contentsOfDirectory(atPath: "/proc/self/\(folder)").count
        }
        try await open(10)
        let (threads, files) = (try count("task"), try count("fd"))
        try await open(40)
        // Each page used to leave a thread and three files behind.
        #expect(try count("task") < threads + 20)
        #expect(try count("fd") < files + 20)
    }

    @Test("Leaves no page processes behind, even from a script that never returns")
    func processes() async throws {
        for path in ["/static", "/loop", "/js"] {
            _ = try? await browser.open(server.url(path), timeout: .seconds(1))
        }
        var running = Self.pageProcesses()
        for _ in 0..<50 where !running.isEmpty {
            try await Task.sleep(for: .milliseconds(100))
            running = Self.pageProcesses()
        }
        #expect(running.isEmpty)
    }

    private static func pageProcesses() -> [String] {
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: "/proc"))?.filter { Int($0) != nil } ?? []
        return ids.filter { id in
            let command = FileManager.default.contents(atPath: "/proc/\(id)/cmdline") ?? Data()
            return String(decoding: command, as: UTF8.self).contains("WPEWebProcess")
        }
    }
    #endif
}
