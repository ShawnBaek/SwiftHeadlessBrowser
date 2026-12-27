import SwiftHeadlessBrowser
import Vapor

struct Quote: Content {
    var text: String
    var author: String
}

let app = try await Application.make(.detect())
app.http.server.configuration.hostname = "0.0.0.0"  // reachable from outside a container
let browser = HeadlessBrowser()  // one for the whole server

// curl localhost:8080/quotes
app.get("quotes") { request async throws -> [Quote] in
    do {
        let page = try await browser.open(
            URL(string: "https://quotes.toscrape.com/js/")!, waitUntil: .selector(".quote"), timeout: .seconds(15))
        return try page.select(".quote").map { quote in
            Quote(
                text: try quote.select(".text").first?.text ?? "",
                author: try quote.select(".author").first?.text ?? "")
        }
    } catch let error as BrowserError {
        throw Abort(.badGateway, reason: error.localizedDescription)
    }
}

try await app.execute()
try await app.asyncShutdown()
