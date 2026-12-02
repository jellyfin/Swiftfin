// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SwiftfinMacPrototype",
    defaultLocalization: "fr",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/jellyfin/jellyfin-sdk-swift.git", exact: "3.4.0"),
        .package(url: "https://github.com/kean/Get", exact: "2.2.1"),
    ],
    targets: [
        .executableTarget(
            name: "SwiftfinMacPrototype",
            dependencies: [
                .product(name: "JellyfinAPI", package: "jellyfin-sdk-swift"),
                .product(name: "Get", package: "Get"),
            ],
            resources: [.copy("Artwork")]
        ),
        .testTarget(
            name: "SwiftfinMacPrototypeTests",
            dependencies: [
                "SwiftfinMacPrototype",
                .product(name: "Get", package: "Get"),
                .product(name: "JellyfinAPI", package: "jellyfin-sdk-swift"),
            ]
        ),
    ]
)
