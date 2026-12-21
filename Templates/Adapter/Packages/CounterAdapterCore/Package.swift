// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "CounterAdapterCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [.library(name: "CounterAdapterCore", targets: ["CounterAdapterCore"])],
    dependencies: [
        .package(path: "../../../../Packages/DialAdapterKit"),
        .package(url: "https://github.com/SFSafeSymbols/SFSafeSymbols", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "CounterAdapterCore",
            dependencies: ["DialAdapterKit", "SFSafeSymbols"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "CounterAdapterCoreTests",
            dependencies: ["CounterAdapterCore", "DialAdapterKit"]
        )
    ]
)
