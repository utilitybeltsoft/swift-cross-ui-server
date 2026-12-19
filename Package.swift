// swift-tools-version: 6.2
import PackageDescription

let swiftCrossUI: Package.Dependency = Context.environment["SWIFTCROSSUI_SOURCE"].map {
    .package(name: "swift-cross-ui", path: $0)
} ?? .package(url: "https://github.com/moreSwift/swift-cross-ui.git", exact: "0.11.0")

let package = Package(
    name: "PhoenixApproach",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ServerBackend", targets: ["ServerBackend"]),
        .library(name: "ServerHosting", targets: ["ServerHosting"]),
    ],
    dependencies: [
        swiftCrossUI,
        .package(url: "https://github.com/apple/swift-crypto.git", from: "5.2.0"),
    ],
    targets: [
        .target(
            name: "ServerBackend",
            dependencies: [.product(name: "SwiftCrossUI", package: "swift-cross-ui")],
            resources: [.copy("browser-runtime.js"), .copy("base.css")],
            // Match the upstream backend protocol's closure sendability.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "ServerHosting",
            dependencies: [
                "ServerBackend",
                .product(name: "SwiftCrossUI", package: "swift-cross-ui"),
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        .testTarget(
            name: "ServerBackendTests",
            dependencies: ["ServerBackend", .product(name: "SwiftCrossUI", package: "swift-cross-ui")]
        ),
        .testTarget(
            name: "ServerHostingTests",
            dependencies: ["ServerHosting", "ServerBackend", .product(name: "SwiftCrossUI", package: "swift-cross-ui")]
        ),
    ]
)
