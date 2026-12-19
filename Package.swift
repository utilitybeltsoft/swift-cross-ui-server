// swift-tools-version: 6.2
import PackageDescription

let swiftCrossUIPath = Context.environment["SWIFTCROSSUI_SOURCE"] ?? "../swift-cross-ui-main"

let package = Package(
    name: "PhoenixApproach",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ServerBackend", targets: ["ServerBackend"]),
        .library(name: "ServerHosting", targets: ["ServerHosting"]),
    ],
    dependencies: [
        .package(name: "swift-cross-ui", path: swiftCrossUIPath),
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
