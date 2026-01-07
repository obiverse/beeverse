# BeeVerse

> One seed, all keys. Sovereign by design.

BeeVerse is a sovereign computing layer for Apple platforms (iOS, macOS, iPadOS, tvOS, visionOS). It provides the foundation for building applications where users truly own their identity, data, and keys.

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                      BeeVerse App                            │
│                   (SwiftUI / UIKit)                         │
├─────────────────────────────────────────────────────────────┤
│                      Kernel                                  │
│   ┌─────────┐  ┌─────────┐  ┌─────────┐  ┌─────────┐       │
│   │/identity│  │ /vault  │  │ /wallet │  │ /nostr  │       │
│   │(derived)│  │(encrypt)│  │(Bitcoin)│  │(social) │       │
│   └─────────┘  └─────────┘  └─────────┘  └─────────┘       │
├─────────────────────────────────────────────────────────────┤
│                    MasterKey                                 │
│           One seed → All identities                         │
│      Bitcoin │ Nostr │ WireGuard │ Mobi                     │
├─────────────────────────────────────────────────────────────┤
│                   Nine S Core                                │
│            Scroll │ Namespace │ Kernel                       │
│         5 operations │ Path routing │ Composition            │
└─────────────────────────────────────────────────────────────┘
```

## Layers

### Layer 0: Nine S Core
The frozen protocol - five operations, never a sixth:
- `read(path)` → Know what exists
- `write(path, data)` → Create or update
- `list(prefix)` → Enumerate paths
- `watch(pattern)` → Observe changes
- `close()` → Release resources

### Layer 1: Security
- **MasterKey**: BIP-39 mnemonic → all derived keys
- **Vault**: XChaCha20-Poly1305 encrypted storage
- **Identity**: Nostr (NIP-06), Bitcoin (BIP-84), WireGuard, Mobi

### Layer 2: Wallet
Abstract protocols for Bitcoin/Lightning integration:
- **WalletProvider**: Core operations
- **LightningProvider**: Lightning-specific
- Pluggable: Breez SDK, LDK Node, BDK

### Layer 3: Communication
- **Nostr**: Decentralized social/messaging
- **NostrSigner**: BIP-340 Schnorr signatures

## Quick Start

```swift
import BeeVerse

// Create a new sovereign identity
let (kernel, master, mnemonic) = try await BeeVerse.create(
    dataDirectory: appDataDir
)

// CRITICAL: User must backup mnemonic!
print("Backup: \(mnemonic)")

// Access identities via paths
let npub = try await kernel.read("/identity/npub")
let mobi = try await kernel.read("/identity/mobi")

// Store encrypted data
_ = try await kernel.write("/vault/notes/diary", data: [
    "content": "Today was a good day..."
])

// Clean up sensitive data
master.zeroize()
```

## Installation

Add to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/obiverse/beeverse.git", from: "0.1.0")
]
```

## Platforms

- iOS 16+
- macOS 13+
- iPadOS 16+
- tvOS 16+
- watchOS 9+
- visionOS 1+

## Philosophy

### The Five Frozen Operations
New capabilities emerge from new Namespaces, never new operations. This is the categorical imperative: code as if your pattern were universal law.

### One Seed, All Keys
From a single BIP-39 mnemonic, deterministically derive:
- Bitcoin keys (BIP-84 Native SegWit)
- Nostr identity (NIP-06)
- WireGuard VPN keys
- Mobi human-readable identifier

### Sovereignty
Your data. Your keys. Your rules. No third parties required.

## License

MIT OR Apache-2.0

Copyright (c) 2024-2025 OBIVERSE LLC
