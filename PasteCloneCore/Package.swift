// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PasteCloneCore",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "PasteCloneCore", targets: ["PasteCloneCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "PasteCloneCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .testTarget(
            name: "PasteCloneCoreTests",
            dependencies: ["PasteCloneCore"]
        )
    ]
)
