// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "ResolveAdapterCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [.library(name: "ResolveAdapterCore", targets: ["ResolveAdapterCore"])],
    dependencies: [
        .package(path: "../../../../Packages/DialAdapterKit"),
        .package(url: "https://github.com/SFSafeSymbols/SFSafeSymbols", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "ResolveAdapterCore",
            dependencies: ["DialAdapterKit", .product(name: "SFSafeSymbols", package: "SFSafeSymbols")],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "ResolveAdapterCoreTests", dependencies: ["ResolveAdapterCore"])
    ]
)
