import Foundation
import Testing
import SwiftHeadlessBrowser

/// Real sites change, so these run only when asked for: `LIVE_SITES=1 swift test --filter LiveSiteTests`.
@Suite("Live sites", .enabled(if: ProcessInfo.processInfo.environment["LIVE_SITES"] == "1"))
struct LiveSiteTests {
    @Test("Finds jobs on a Greenhouse board")
    func greenhouse() async throws {
        let page = try await HeadlessBrowser().open(
            URL(string: "https://boards.greenhouse.io/anthropic")!, waitUntil: .selector("a[href*='/jobs/']"))
        #expect(try !page.select("a[href*='/jobs/']").isEmpty)
    }

    @Test("Finds quotes that a script writes into the page")
    func quotes() async throws {
        let page = try await HeadlessBrowser().open(URL(string: "https://quotes.toscrape.com/js/")!)
        #expect(try page.select(".quote").count == 10)
    }
}
