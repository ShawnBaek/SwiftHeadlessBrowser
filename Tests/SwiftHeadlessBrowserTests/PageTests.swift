import Foundation
import Testing
@testable import SwiftHeadlessBrowser

@Suite("Page")
struct PageTests {
    let page = try! HTMLPage(response: PageResponse(
        url: URL(string: "https://example.com/jobs/")!,
        html: """
            <title>Jobs</title>
            <div class="card" id="one"><a href="../about">About  <b>us</b></a></div>
            <div class="card"><a href="https://other.example/x">Other</a><a>No link</a></div>
            """))

    @Test("Selects elements and reads them")
    func select() throws {
        #expect(page.title == "Jobs")
        #expect(try page.select(".card").count == 2)
        #expect(try page.select("#one a").first?.text == "About us")
        #expect(try page.select("article").isEmpty)
        #expect(try page.select(".card").last?.select("a").count == 2)
        #expect(throws: BrowserError.invalidSelector("a[")) { try page.select("a[") }
    }

    @Test("Resolves links against the page")
    func links() throws {
        let links = try page.select("a")
        #expect(links.map { $0.url("href")?.absoluteString }
            == ["https://example.com/about", "https://other.example/x", nil])
        #expect(links[0].attribute("href") == "../about")
        #expect(links[2].attribute("href") == nil)
    }

    @Test("Can be read from many tasks at once")
    func sharing() async throws {
        await withTaskGroup(of: Int?.self) { group in
            for _ in 0..<50 { group.addTask { try? page.select("div a, .card > a").count } }
            for await count in group { #expect(count == 3) }
        }
    }
}

@Suite("Engine and limits")
struct EngineTests {
    actor Gauge {
        private(set) var highest = 0
        private var current = 0
        func enter() { current += 1; highest = max(highest, current) }
        func leave() { current -= 1 }
    }

    struct SlowEngine: BrowserEngine {
        let gauge: Gauge
        func load(_ request: PageRequest) async throws -> PageResponse {
            await gauge.enter()
            try? await Task.sleep(for: .milliseconds(20))
            await gauge.leave()
            if request.url.path == "/fail" { throw BrowserError.timedOut(request.url) }
            return PageResponse(url: request.url, html: "<p>stub</p>")
        }
    }

    @Test("A custom engine works, and failures give their slot back")
    func limit() async throws {
        let gauge = Gauge()
        let browser = HeadlessBrowser(engine: SlowEngine(gauge: gauge), maxConcurrentPages: 3)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<20 {
                let url = URL(string: "https://example.com/\(index.isMultiple(of: 2) ? "ok" : "fail")")!
                group.addTask { _ = try? await browser.open(url) }
            }
        }
        #expect(await gauge.highest == 3)
        #expect(try await browser.open(URL(string: "https://example.com")!).select("p").count == 1)
    }

    @Test("A cancelled wait for a slot doesn't use one up")
    func cancelledWait() async throws {
        let semaphore = AsyncSemaphore(count: 1)
        try await semaphore.acquire()
        let waiting = Task { try await semaphore.acquire() }
        try await Task.sleep(for: .milliseconds(50))
        waiting.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
        await semaphore.release()
        try await semaphore.acquire()
    }
}
