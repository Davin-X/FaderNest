// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FaderNest",
    platforms: [.macOS("14.0")],
    dependencies: [
        .package(path: "Vendor/MacBrightnessKit")
    ],
    targets: [
        .target(name: "AudioBridge"),
        .executableTarget(
            name: "FaderNest",
            dependencies: ["AudioBridge", .product(name: "MacBrightnessKit", package: "MacBrightnessKit")]
        ),
        .testTarget(
            name: "FaderNestTests",
            dependencies: ["FaderNest"]
        )
    ]
)
