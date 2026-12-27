# Contributing

Open an issue before a large change. For a bug, include the package version, the platform, and a URL or a few lines of HTML that show it.

## Run the tests

The tests start their own local web server, so they need no internet access. Run both platforms before a pull request:

```bash
swift test               # macOS, in WKWebView
Scripts/test-linux.sh    # Linux, in WPE WebKit
```

`Scripts/test-linux.sh` uses [Apple's container tool](https://github.com/apple/container) on a Mac with Apple silicon. Set it up once:

```bash
brew install container
container system start
```

The first run downloads the Swift image (about 4 GB unpacked) and installs WPE WebKit in it. Arguments go to `swift test`, as in `Scripts/test-linux.sh --filter BrowserTests`.

Containers block WebKit's sandbox, so this tests pages without it, as most servers run them. Add `SANDBOX=1` to test with it. Run both if you change anything about how WebKit starts.

Two tests read real websites. They are off by default, because sites change:

```bash
LIVE_SITES=1 swift test --filter LiveSiteTests
```

## How it fits together

| File | Job |
|---|---|
| `HeadlessBrowser.swift` | The public entry point. Checks the URL and limits how many pages load at once. |
| `BrowserEngine.swift` | The protocol between the browser and an engine, and the request and response types. |
| `WebKitEngine.swift` | Takes one page from request to HTML: waiting, timeouts, cancellation. Shared by all platforms. |
| `WebView+Apple.swift`, `WebView+Linux.swift` | The platform's web view behind one small interface. |
| `LinuxSandbox.swift` | Decides whether pages can run in WebKit's sandbox. |
| `PageScript.swift` | The JavaScript that decides when a page is ready. |
| `Sources/WPEView` | A small C layer over WPE, whose signals and casts are C macros. |
| `HTMLPage.swift` | Reads the finished HTML. |
| `Deprecated.swift` | The 0.1 API. |

`Examples` holds a Vapor and a Hummingbird server. They use this checkout of the package, so run them after changing the public API. `Examples/Dockerfile` deploys either one.

A change in behavior belongs in the shared code, with a test in `BrowserTests` that both platforms run.
