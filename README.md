<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/readme-design/cover-dark.png">
  <img src="docs/readme-design/cover.png" width="936" alt="SwiftHeadlessBrowser">
</picture>

**Read a page after its JavaScript runs, directly from Swift.**

Open a URL with Lightpanda, then use SwiftSoup selectors to find links and text in the rendered HTML.

<p><a href="#installation">Install</a> · <a href="#usage">Example</a> · <a href="#css-selectors">Selectors</a> · <a href="#how-it-works">How it works</a></p>

## Open your first page

After adding the package, run this in an async context that can throw.

```swift
import Foundation
import SwiftHeadlessBrowser

let browser = try await HeadlessBrowser.create()
let url = URL(string: "https://example.com")!
let page: HTMLPage = try await browser.open(url).execute()
let links: Result<[HTMLLink], ActionError> =
    page.findElements(.cssSelector("a"))

if case .success(let items) = links {
    for item in items { print(item.text ?? "") }
}
```

You should see the link text in the console. The first run downloads [Lightpanda](https://lightpanda.io/) to `~/.cache/swift-headless-browser/`. Later runs reuse it.

**Swift 6 · macOS and Linux · MIT**

## Installation

Add the package and link the product to your target.

This example pins the [source revision](https://github.com/ShawnBaek/SwiftHeadlessBrowser/commit/637d3d0c5a932e6ab2a4425df29ec5d46b6dc652) used here. The repository has no release tag yet.

```swift
dependencies: [
    .package(
        url: "https://github.com/ShawnBaek/SwiftHeadlessBrowser.git",
        revision: "637d3d0c5a932e6ab2a4425df29ec5d46b6dc652"
    )
]
```

```swift
.target(name: "YourApp", dependencies: ["SwiftHeadlessBrowser"])
```

You don’t need Chrome. Make sure the first run can reach the Lightpanda download.

---

## Usage

```swift
import Foundation
import SwiftHeadlessBrowser

let browser = try await HeadlessBrowser.create()

// Load a JS-rendered page
let page: HTMLPage = try await browser.open(
    URL(string: "https://boards.greenhouse.io/anthropic")!
).execute()

// Extract job listings
let links: Result<[HTMLLink], ActionError> = page.findElements(.cssSelector("a[href*='/jobs/']"))
if case .success(let elements) = links {
    for el in elements {
        let id = el.href?.split(separator: "/").last ?? ""
        let title = el.text ?? ""
        print("id=\(id) title=\(title)")
    }
}
```

---

## CSS Selectors

| Selector | Example |
|----------|---------|
| `.id("value")` | `.id("header")` |
| `.class("value")` | `.class("job-card")` |
| `.name("value")` | `.name("email")` |
| `.cssSelector("query")` | `.cssSelector("a[href*='/jobs/']")` |
| `.attribute("key", "val")` | `.attribute("data-id", "123")` |
| `.contains("key", "val")` | `.contains("href", "/careers/")` |

---

## How It Works

1. `HeadlessBrowser.create()` downloads [Lightpanda](https://lightpanda.io/) to `~/.cache/swift-headless-browser/` (first run only, ~18MB)
2. Runs `lightpanda fetch --dump html` as a subprocess — renders full JavaScript
3. [SwiftSoup](https://github.com/scinfu/SwiftSoup) parses the returned HTML for element extraction

12 source files. Only dependency: SwiftSoup.

---

## Test Results

Sample output from an earlier run. Live job postings and timings change.

```
ANTHROPIC: id=5023394008 title=Anthropic AI Safety Fellow
ANTHROPIC: id=5062955008 title=Applied Safety Research Engineer, Safeguards
SPOTIFY:   id=31b21dea   title=Apply
SPOTIFY:   id=7426b51c   title=Apply
```

This example run took about five seconds for five tests in three suites. Results from job boards change over time.

---

## License

MIT License - See [LICENSE](LICENSE) file.
