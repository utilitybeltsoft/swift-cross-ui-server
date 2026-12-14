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
    ],
    dependencies: [
        .package(name: "swift-cross-ui", path: swiftCrossUIPath),
        .package(url: "https://github.com/vapor/vapor.git", from: "4.110.1"),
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
        .executableTarget(
            name: "GalleryServer",
            dependencies: ["GalleryDemo", "ServerBackend", .product(name: "Vapor", package: "vapor")]
        ),
        .executableTarget(name: "GalleryCGI", dependencies: ["GalleryDemo", "ServerBackend"]),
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
