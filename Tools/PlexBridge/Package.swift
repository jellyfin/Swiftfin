// swift-tools-version: 6.0

// Builds the Plex bridge on its own so it can be tested without Xcode, including on Linux.

import PackageDescription

let package = Package(
    name: "PlexBridge",
    platforms: [.macOS(.v15), .iOS(.v18), .tvOS(.v18)],
    products: [.library(name: "PlexBridge", targets: ["PlexBridge"])],
    targets: [
        .target(name: "PlexBridge"),
        .target(name: "Ratings"),
        .testTarget(name: "PlexBridgeTests", dependencies: ["PlexBridge"]),
        .testTarget(name: "RatingsTests", dependencies: ["Ratings"]),
    ],
    swiftLanguageModes: [.v5]
)
