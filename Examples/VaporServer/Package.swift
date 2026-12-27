// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "VaporServer",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.122.4"),
        .package(path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "App",
            dependencies: [
                .product(name: "Vapor", package: "vapor"),
                .product(name: "SwiftHeadlessBrowser", package: "SwiftHeadlessBrowser"),
            ]
        )
    ]
)
