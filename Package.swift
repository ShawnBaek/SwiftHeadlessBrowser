// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "SwiftHeadlessBrowser",
    platforms: [.macOS(.v13), .iOS(.v16), .visionOS(.v1)],
    products: [
        .library(name: "SwiftHeadlessBrowser", targets: ["SwiftHeadlessBrowser"])
    ],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.7.0")
    ],
    targets: [
        .target(name: "SwiftHeadlessBrowser", dependencies: ["SwiftSoup"]),
        .testTarget(name: "SwiftHeadlessBrowserTests", dependencies: ["SwiftHeadlessBrowser"]),
    ]
)

// Apple platforms have WebKit in the system. Linux uses WPE, the WebKit port made for
// devices without a desktop, which the system's package manager installs.
#if os(Linux)
let packages: [SystemPackageProvider] = [.apt(["libwpewebkit-2.0-dev", "libwpebackend-fdo-1.0-dev"])]
package.targets += [
    .systemLibrary(name: "CWPEWebKit", pkgConfig: "wpe-webkit-2.0", providers: packages),
    .systemLibrary(name: "CWPEBackendFDO", pkgConfig: "wpebackend-fdo-1.0", providers: packages),
    .target(name: "WPEView", dependencies: ["CWPEWebKit", "CWPEBackendFDO"]),
]
package.targets.first { $0.name == "SwiftHeadlessBrowser" }?.dependencies.append("WPEView")
#endif
