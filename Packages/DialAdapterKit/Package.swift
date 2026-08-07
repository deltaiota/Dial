// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "DialAdapterKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "DialAdapterKit", targets: ["DialAdapterKit"])
    ],
    targets: [
        .target(name: "DialAdapterKit"),
        .testTarget(name: "DialAdapterKitTests", dependencies: ["DialAdapterKit"])
    ]
)
