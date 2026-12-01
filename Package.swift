// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClaudePace",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TokenCore"),
        .executableTarget(name: "TokenWidget", dependencies: ["TokenCore"]),
        .testTarget(name: "TokenCoreTests", dependencies: ["TokenCore"]),
    ]
)
