// swift-tools-version: 6.2
import PackageDescription

let swiftCrossUIPath = Context.environment["SWIFTCROSSUI_SOURCE"] ?? "../swift-cross-ui-main"

let package = Package(
    name: "PhoenixApproach",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ServerBackend", targets: ["ServerBackend"]),
        .executable(name: "GalleryServer", targets: ["GalleryServer"]),
        .executable(name: "GalleryCGI", targets: ["GalleryCGI"]),
        .executable(name: "CounterServer", targets: ["CounterServer"]),
        .executable(name: "CounterCGI", targets: ["CounterCGI"]),
    ],
    dependencies: [
        .package(name: "swift-cross-ui", path: swiftCrossUIPath),
        .package(url: "https://github.com/vapor/vapor.git", from: "4.110.1"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "5.2.0"),
    ],
    targets: [
        .target(
            name: "ServerBackend",
            dependencies: [.product(name: "SwiftCrossUI", package: "swift-cross-ui")],
            resources: [.copy("browser-runtime.js")],
            // Match the upstream backend protocol's closure sendability.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "GalleryDemo",
            dependencies: ["ServerBackend", .product(name: "SwiftCrossUI", package: "swift-cross-ui")],
            resources: [.copy("sample.png"), .copy("gallery.css")]
        ),
        .target(
            name: "CounterDemo",
            dependencies: ["ServerBackend", .product(name: "SwiftCrossUI", package: "swift-cross-ui")]
        ),
        .executableTarget(
            name: "GalleryServer",
            dependencies: ["GalleryDemo", "ServerBackend", .product(name: "Vapor", package: "vapor")]
        ),
        .executableTarget(name: "GalleryCGI", dependencies: ["GalleryDemo", "ServerBackend"]),
        .executableTarget(
            name: "CounterServer",
            dependencies: [
                "ServerBackend",
                "CounterDemo",
                .product(name: "Vapor", package: "vapor"),
            ]
        ),
        .executableTarget(
            name: "CounterCGI",
            dependencies: [
                "ServerBackend",
                "CounterDemo",
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        .testTarget(
            name: "ServerBackendTests",
            dependencies: [
                "GalleryDemo",
                "ServerBackend",
                .product(name: "SwiftCrossUI", package: "swift-cross-ui"),
            ]
        ),
    ]
)
