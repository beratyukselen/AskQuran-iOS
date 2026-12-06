// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "QuranCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "QuranCore",
            targets: ["QuranCore"]
        )
    ],
    targets: [
        .target(
            name: "QuranCore"
        ),
        .testTarget(
            name: "QuranCoreTests",
            dependencies: ["QuranCore"]
        ),
    ]
)
