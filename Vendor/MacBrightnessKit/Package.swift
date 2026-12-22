// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "MacBrightnessKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(
            name: "MacBrightnessKit",
            targets: ["MacBrightnessKit"]
        )
    ],
    targets: [
        .target(name: "MacBrightnessKit")
    ],
    swiftLanguageModes: [.v6]
)
