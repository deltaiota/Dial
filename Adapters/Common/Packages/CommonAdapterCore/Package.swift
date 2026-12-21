// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "CommonAdapterCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [.library(name: "CommonAdapterCore", targets: ["CommonAdapterCore"])],
    dependencies: [
        .package(path: "../../../../Packages/DialAdapterKit"),
        .package(url: "https://github.com/SFSafeSymbols/SFSafeSymbols", from: "7.0.0")
    ],
    targets: [
        .target(name: "CommonAdapterCore", dependencies: ["DialAdapterKit", "SFSafeSymbols"], resources: [.process("Resources")]),
        .testTarget(name: "CommonAdapterCoreTests", dependencies: ["CommonAdapterCore", "DialAdapterKit"])
    ]
)
