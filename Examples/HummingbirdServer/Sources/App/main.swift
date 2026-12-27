import Foundation
import Hummingbird
import SwiftHeadlessBrowser

struct Quote: ResponseEncodable {
    var text: String
    var author: String
}

let browser = HeadlessBrowser()  // one for the whole server
let router = Router()

// curl localhost:8080/quotes
router.get("quotes") { _, _ -> [Quote] in
    do {
        let page = try await browser.open(
            URL(string: "https://quotes.toscrape.com/js/")!, waitUntil: .selector(".quote"), timeout: .seconds(15))
        return try page.select(".quote").map { quote in
            Quote(
                text: try quote.select(".text").first?.text ?? "",
                author: try quote.select(".author").first?.text ?? "")
        }
    } catch let error as BrowserError {
        throw HTTPError(.badGateway, message: error.localizedDescription)
    }
}

let app = Application(router: router, configuration: .init(address: .hostname("0.0.0.0", port: 8080)))
try await app.runService()
