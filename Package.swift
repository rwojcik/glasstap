// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GlassTap",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "TouchCore", targets: ["TouchCore"]),
        .executable(name: "GlassTap", targets: ["GlassTap"])
    ],
    targets: [
        .target(name: "TouchCore"),
        .target(name: "TouchPlatform", dependencies: ["TouchCore"]),
        .executableTarget(name: "GlassTap", dependencies: ["TouchCore", "TouchPlatform"]),
        .testTarget(name: "TouchCoreTests", dependencies: ["TouchCore"])
    ]
)
