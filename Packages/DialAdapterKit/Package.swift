// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "DialAdapterKit",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "DialAdapterKit", targets: ["DialAdapterKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/SFSafeSymbols/SFSafeSymbols", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "DialAdapterKit",
            dependencies: [.product(name: "SFSafeSymbols", package: "SFSafeSymbols")],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "DialAdapterKitTests", dependencies: ["DialAdapterKit"])
    ]
)
