// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cull",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CullCore"),
        .executableTarget(name: "Cull", dependencies: ["CullCore"]),
        .testTarget(name: "CullCoreTests", dependencies: ["CullCore"]),
        .testTarget(name: "CullTests", dependencies: ["Cull", "CullCore"]),
    ]
)
