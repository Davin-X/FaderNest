// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FaderNest",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(url: "https://github.com/taketaku/MacBrightnessKit", from: "0.1.0")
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
