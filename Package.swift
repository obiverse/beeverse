// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "BeeVerse",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
        .tvOS(.v16),
        .watchOS(.v9),
        .visionOS(.v1)
    ],
    products: [
        // MARK: - Layer 0: Nine S Core
        // The frozen protocol: Five operations, never a sixth.
        .library(
            name: "NineSCore",
            targets: ["NineSCore"]
        ),

        // MARK: - Layer 1: Security & Identity
        // One seed, all keys. Sovereign by design.
        .library(
            name: "BeeVerseSecurity",
            targets: ["BeeVerseSecurity"]
        ),

        // MARK: - Layer 2: Wallet Protocols
        // Abstract wallet capabilities (BTK, LDK, Breez can implement)
        .library(
            name: "BeeVerseWallet",
            targets: ["BeeVerseWallet"]
        ),

        // MARK: - Layer 3: Communication
        // Nostr, messaging, relay management
        .library(
            name: "BeeVerseComms",
            targets: ["BeeVerseComms"]
        ),

        // MARK: - Full Stack
        // Everything bundled for app development
        .library(
            name: "BeeVerse",
            targets: ["BeeVerse"]
        ),
    ],
    dependencies: [
        // Cryptography
        .package(url: "https://github.com/GigaBitcoin/secp256k1.swift.git", from: "0.18.0"),

        // Bitcoin HD Derivation
        .package(url: "https://github.com/KevinVitale/WalletKit.git", branch: "main"),

        // Nostr Protocol
        .package(url: "https://github.com/nostr-sdk/nostr-sdk-ios.git", from: "0.1.0"),
    ],
    targets: [
        // =====================================================================
        // LAYER 0: Nine S Core - The Frozen Protocol
        // =====================================================================
        .target(
            name: "NineSCore",
            dependencies: [],
            path: "Sources/NineSCore"
        ),
        .testTarget(
            name: "NineSCoreTests",
            dependencies: ["NineSCore"],
            path: "Tests/NineSCoreTests"
        ),

        // =====================================================================
        // LAYER 1: Security - MasterKey, Vault, Identity
        // =====================================================================
        .target(
            name: "BeeVerseSecurity",
            dependencies: [
                "NineSCore",
                .product(name: "secp256k1", package: "secp256k1.swift"),
                .product(name: "WalletKit", package: "WalletKit"),
            ],
            path: "Sources/BeeVerseSecurity"
        ),
        .testTarget(
            name: "BeeVerseSecurityTests",
            dependencies: ["BeeVerseSecurity"],
            path: "Tests/BeeVerseSecurityTests"
        ),

        // =====================================================================
        // LAYER 2: Wallet - Protocol definitions for Bitcoin/Lightning
        // =====================================================================
        .target(
            name: "BeeVerseWallet",
            dependencies: [
                "NineSCore",
                "BeeVerseSecurity",
            ],
            path: "Sources/BeeVerseWallet"
        ),
        .testTarget(
            name: "BeeVerseWalletTests",
            dependencies: ["BeeVerseWallet"],
            path: "Tests/BeeVerseWalletTests"
        ),

        // =====================================================================
        // LAYER 3: Communication - Nostr, Messaging
        // =====================================================================
        .target(
            name: "BeeVerseComms",
            dependencies: [
                "NineSCore",
                "BeeVerseSecurity",
                .product(name: "NostrSDK", package: "nostr-sdk-ios"),
            ],
            path: "Sources/BeeVerseComms"
        ),
        .testTarget(
            name: "BeeVerseCommsTests",
            dependencies: ["BeeVerseComms"],
            path: "Tests/BeeVerseCommsTests"
        ),

        // =====================================================================
        // FULL STACK: BeeVerse - Complete sovereign OS layer
        // =====================================================================
        .target(
            name: "BeeVerse",
            dependencies: [
                "NineSCore",
                "BeeVerseSecurity",
                "BeeVerseWallet",
                "BeeVerseComms",
            ],
            path: "Sources/BeeVerse"
        ),
        .testTarget(
            name: "BeeVerseTests",
            dependencies: ["BeeVerse"],
            path: "Tests/BeeVerseTests"
        ),
    ]
)
