// swift-tools-version: 6.2
import PackageDescription

let swiftCrossUIPath = Context.environment["SWIFTCROSSUI_SOURCE"] ?? "../../../swift-cross-ui-main"

let package = Package(
    name: "PhoenixGallery",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "GalleryServer", targets: ["GalleryServer"]),
        .executable(name: "GalleryCGI", targets: ["GalleryCGI"]),
    ],
    dependencies: [
        .package(name: "PhoenixApproach", path: "../.."),
        .package(name: "swift-cross-ui", path: swiftCrossUIPath),
        .package(url: "https://github.com/vapor/vapor.git", from: "4.110.1"),
    ],
    targets: [
        .target(
            name: "GalleryDemo",
            dependencies: [
                .product(name: "ServerBackend", package: "PhoenixApproach"),
                .product(name: "ServerHosting", package: "PhoenixApproach"),
                .product(name: "SwiftCrossUI", package: "swift-cross-ui"),
            ],
            resources: [.copy("sample.png"), .copy("gallery.css")]
        ),
        .executableTarget(
            name: "GalleryServer",
            dependencies: [
                "GalleryDemo",
                .product(name: "ServerBackend", package: "PhoenixApproach"),
                .product(name: "ServerHosting", package: "PhoenixApproach"),
                .product(name: "Vapor", package: "vapor"),
            ]
        ),
        .executableTarget(
            name: "GalleryCGI",
            dependencies: ["GalleryDemo", .product(name: "ServerHosting", package: "PhoenixApproach")]
        ),
        .testTarget(
            name: "GalleryTests",
            dependencies: ["GalleryDemo", .product(name: "ServerBackend", package: "PhoenixApproach")],
            path: "Tests"
        ),
    ]
)
