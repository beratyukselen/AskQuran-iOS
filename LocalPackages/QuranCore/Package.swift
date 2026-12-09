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
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "QuranCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .testTarget(
            name: "QuranCoreTests",
            dependencies: [
                "QuranCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
    ]
)
