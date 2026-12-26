// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MagpieCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "MagpieCore", targets: ["MagpieCore"]),
    ],
    targets: [
        .target(name: "MagpieCore"),
        .executableTarget(name: "link-check", dependencies: ["MagpieCore"]),
        .testTarget(name: "MagpieCoreTests", dependencies: ["MagpieCore"]),
    ]
)
