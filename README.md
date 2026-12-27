<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/readme-design/cover-dark.png">
  <img src="docs/readme-design/cover.png" width="936" alt="SwiftHeadlessBrowser">
</picture>

**Read a page after its JavaScript runs, directly from Swift.**

Open a URL in WebKit without a window, then use CSS selectors to read the rendered page. The same code runs in a server on Linux or macOS, a macOS app, and an iOS app.

```swift
import Foundation
import SwiftHeadlessBrowser

let browser = HeadlessBrowser()
let page = try await browser.open(URL(string: "https://quotes.toscrape.com/js/")!)

for quote in try page.select(".quote .text") {
    print(quote.text)
}
```

<p><a href="#install">Install</a> · <a href="#use">Use</a> · <a href="#use-it-in-a-server">Vapor and Hummingbird</a> · <a href="#deploy-to-linux">Deploy to Linux</a> · <a href="#limits">Limits</a> · <a href="#move-from-01">Move from 0.1</a></p>

| Where | Engine | Needs |
|---|---|---|
| Linux server | [WPE WebKit](https://wpewebkit.org) | Two system packages, no display or GPU |
| macOS 13+ server | `WKWebView` | [A free main thread](#on-a-mac) |
| macOS 13+, iOS 16+, visionOS 1+ app | `WKWebView` | Nothing |

## Install

You need Swift 6.4 or later.

```swift
dependencies: [
    .package(url: "https://github.com/ShawnBaek/SwiftHeadlessBrowser.git", from: "0.2.0")
],
targets: [
    .target(name: "YourApp", dependencies: ["SwiftHeadlessBrowser"])
]
```

On Linux, also install WPE WebKit. Debian 13 (trixie) has it, and so does the official `swift:6.4-trixie` image after this:

```bash
apt-get install libwpewebkit-2.0-dev libwpebackend-fdo-1.0-dev pkg-config
```

The only Swift dependency is [SwiftSoup](https://github.com/scinfu/SwiftSoup), which reads the HTML.

## Use

Create one `HeadlessBrowser` and share it. It is safe to call from many tasks at once.

### Wait for the right moment

By default, `open` waits until the page has loaded and its requests have been quiet for half a second. When you know what you need, say so. It is faster and more reliable.

```swift
let page = try await browser.open(url, waitUntil: .selector(".job-card"), timeout: .seconds(10))
```

| Condition | Ready when |
|---|---|
| `.networkIdle` (default) | Loaded, and no `fetch` or `XMLHttpRequest` for 500 ms. A page that never goes quiet is returned as it is at the timeout. |
| `.selector("css")` | An element matches |
| `.script("window.isReady")` | The JavaScript expression is truthy |
| `.load` | The `load` event has fired |
| `.domContentLoaded` | The HTML is parsed |

### Read the page

```swift
page.title
page.statusCode                    // 404 is a page too, so it doesn't throw
page.url                           // after redirects
page.html                          // after JavaScript

for link in try page.select("a.job") {
    link.text
    link.attribute("data-id")
    link.url("href")               // absolute, even when the page has "../jobs/1"
    try link.select("span")
}
```

### Handle errors

```swift
do {
    let page = try await browser.open(url)
} catch BrowserError.timedOut {
    // The server or the wait condition took too long.
} catch BrowserError.navigationFailed(_, let reason) {
    // DNS, TLS, a refused connection, or a file that isn't a page.
}
```

Cancelling the task stops the page.

### Configure

```swift
let browser = HeadlessBrowser(configuration: .init(
    applicationName: "MyApp/1.0",  // added after WebKit's own User-Agent
    maxConcurrentPages: 8          // others wait their turn; the default is 4
))
```

### Test your code without a browser

```swift
struct StubEngine: BrowserEngine {
    func load(_ request: PageRequest) async throws -> PageResponse {
        PageResponse(url: request.url, html: "<h1>Hello</h1>")
    }
}

let browser = HeadlessBrowser(engine: StubEngine())
```

## Use it in a server

Create one browser for the whole server and call it from your routes. Both examples are complete, runnable packages in [Examples](Examples).

### Vapor

```swift
import SwiftHeadlessBrowser
import Vapor

let app = try await Application.make(.detect())
app.http.server.configuration.hostname = "0.0.0.0"  // reachable from outside a container
let browser = HeadlessBrowser()

app.get("quotes") { request async throws -> [String] in
    let page = try await browser.open(
        URL(string: "https://quotes.toscrape.com/js/")!, waitUntil: .selector(".quote"))
    return try page.select(".quote .text").map(\.text)
}

try await app.execute()
try await app.asyncShutdown()
```

### Hummingbird

```swift
import Foundation
import Hummingbird
import SwiftHeadlessBrowser

let browser = HeadlessBrowser()
let router = Router()

router.get("quotes") { _, _ -> [String] in
    let page = try await browser.open(
        URL(string: "https://quotes.toscrape.com/js/")!, waitUntil: .selector(".quote"))
    return try page.select(".quote .text").map(\.text)
}

let app = Application(router: router)
try await app.runService()
```

Try one:

```bash
cd Examples/VaporServer
swift run App
curl localhost:8080/quotes    # in another terminal
```

### On a Mac

`WKWebView` works in a Vapor or Hummingbird server on macOS, as long as nothing blocks the main thread. Start the server from an async `main`, as above. With Vapor's synchronous `try app.run()`, the main thread waits forever, and `open` throws `BrowserError.mainThreadBlocked` at the timeout.

This was tested from a terminal and as a background launchd job, both while a user was logged in. It hasn't been tested on a Mac where nobody has logged in.

## Deploy to Linux

The same image runs in Docker and in [Apple's container tool](https://github.com/apple/container), with no extra permissions. Put this `Dockerfile` next to your `Package.swift`, with your executable's name in place of `App`:

```dockerfile
FROM swift:6.4-trixie AS build
RUN apt-get update && apt-get install -y --no-install-recommends \
    libwpewebkit-2.0-dev libwpebackend-fdo-1.0-dev pkg-config
WORKDIR /app
COPY . .
RUN swift build -c release && cp "$(swift build -c release --show-bin-path)/App" /server

FROM swift:6.4-trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    libwpewebkit-2.0-1 libwpebackend-fdo-1.0-1 libgles2 ca-certificates \
    && rm -rf /var/lib/apt/lists/* && useradd --create-home app
COPY --from=build /server /usr/local/bin/server
USER app
EXPOSE 8080
CMD ["server"]
```

Add a `.dockerignore` file with the line `.build`, so that your Mac's build stays out of the image.

### Docker

```bash
docker build --tag my-server .
docker run --rm --publish 8080:8080 my-server
```

### Apple container

It needs a Mac with Apple silicon and macOS 26.

```bash
brew install container
container system start
container build --cpus 4 --memory 8g --tag my-server .
container run --rm --memory 2g --publish 8080:8080 my-server
```

Either way, try it with `curl localhost:8080/quotes`.

### Pages and security

WebKit normally runs each page in a sandbox of its own, but most containers don't allow that. There, the page runs with your container as the only boundary, and the server says so once on standard error. A page that exploits a bug in WebKit could then read what your server can read, such as its environment variables. So:

- **If you open pages you don't trust,** give the browser a container of its own, without secrets.
- **If users choose the URLs,** stop the container from reaching internal services and cloud metadata endpoints. WebKit doesn't block private addresses.
- **Rebuild the image regularly.** WebKit's security fixes arrive through Debian.

In Apple's container tool, you can allow the sandbox too. Each container is a virtual machine of its own, so these capabilities give no access to the Mac:

```bash
container run --rm --memory 2g --cap-add CAP_SYS_ADMIN --cap-add CAP_NET_ADMIN --publish 8080:8080 my-server
```

To refuse to run without the sandbox, use `BrowserConfiguration(sandbox: .required)`. `open` then throws `BrowserError.sandboxUnavailable` instead. Outside a container, where nothing else would contain the page, that happens with either setting.

## Limits

- **One page, one read.** You get the page as it was when it became ready. Clicking, typing and screenshots aren't supported.
- **Nothing is on screen.** Pages that load content only when it scrolls into view may not load it.
- **Dialogs are dismissed.** `alert` returns at once, `confirm` returns `false`, and `prompt` returns `null`.
- **Network idle counts scripted requests only,** not WebSockets or requests made by workers and iframes.

## Move from 0.1

0.1 downloaded Lightpanda and ran it as a separate program. 0.2 uses WebKit and downloads nothing. You can delete `~/.cache/swift-headless-browser`.

This 0.1 code still builds, with deprecation warnings:

```swift
let browser = try await HeadlessBrowser.create()
let page: HTMLPage = try await browser.open(url).execute()
let links: Result<[HTMLLink], ActionError> = page.findElements(.cssSelector("a"))
```

These are gone:

| 0.1 | 0.2 |
|---|---|
| `UserAgent`, `create(userAgent:)` | `BrowserConfiguration.applicationName`. The old value was never sent. |
| `create(timeoutInSeconds:)` | `open(_:timeout:)`. The old value was never used. |
| `open(then: .wait(3))` | `open(_:waitUntil:)`. The old value was never used. |
| `Action`, `>>>` | `async` functions |
| `open` throws `ActionError` | `open` throws `BrowserError` |
| `LightpandaEngine` | `WebKitEngine` |
| `BrowserEngine.openURL(_:postAction:)` | `BrowserEngine.load(_:)` |
| `element.text` is optional | `element.text` is a `String` |

## Contribute

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to run the tests on macOS and Linux.

## License

MIT. See [LICENSE](LICENSE).
