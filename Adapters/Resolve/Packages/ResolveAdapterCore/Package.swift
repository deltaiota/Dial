// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "ResolveAdapterCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "ResolveAdapterCore", targets: ["ResolveAdapterCore"])
    ],
    targets: [
        .target(name: "ResolveAdapterCore"),
        .testTarget(
            name: "ResolveAdapterCoreTests",
            dependencies: ["ResolveAdapterCore"],
            resources: [.process("Resources")]
        )
    ]
)
