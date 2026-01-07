// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "BeeVerseApp",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
        .tvOS(.v16),
        .watchOS(.v9),
        .visionOS(.v1)
    ],
    products: [
        .executable(
            name: "BeeVerseApp",
            targets: ["BeeVerseApp"]
        )
    ],
    dependencies: [
        .package(path: ".."),
    ],
    targets: [
        .executableTarget(
            name: "BeeVerseApp",
            dependencies: [
                .product(name: "BeeVerse", package: "beeverse")
            ],
            path: "BeeVerseApp"
        )
    ]
)
