// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "KritaAdapterCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [.library(name: "KritaAdapterCore", targets: ["KritaAdapterCore"])],
    dependencies: [
        .package(path: "../../../../Packages/DialAdapterKit"),
        .package(url: "https://github.com/SFSafeSymbols/SFSafeSymbols", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "KritaAdapterCore",
            dependencies: ["DialAdapterKit", "SFSafeSymbols"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "KritaAdapterCoreTests", dependencies: ["KritaAdapterCore", "DialAdapterKit"])
    ]
)
