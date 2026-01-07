// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # BeeVerse - Sovereign Computing for Apple Platforms
///
/// > "One seed, all keys. Sovereign by design."
///
/// BeeVerse is a sovereign operating system layer for iOS, macOS, and other
/// Apple platforms. It provides:
///
/// - **Nine S Core**: The frozen protocol (5 operations, forever)
/// - **Security**: MasterKey, Vault, Identity (one seed → all keys)
/// - **Wallet**: Abstract Bitcoin/Lightning integration
/// - **Comms**: Nostr messaging and social
///
/// ## Quick Start
///
/// ```swift
/// import BeeVerse
///
/// // Create the sovereign stack
/// let (kernel, master, mnemonic) = try await BeeVerse.create(
///     dataDirectory: appDataDir
/// )
///
/// // IMPORTANT: User must backup mnemonic!
/// print("Backup these words: \(mnemonic)")
///
/// // Access identities
/// let npub = try await kernel.read("/identity/npub")
/// let mobi = try await kernel.read("/identity/mobi")
///
/// // Store encrypted data
/// _ = try await kernel.write("/vault/notes/diary", data: [
///     "content": "Today was a good day..."
/// ])
///
/// // Read it back
/// let note = try await kernel.read("/vault/notes/diary")
///
/// // Clean up sensitive data
/// master.zeroize()
/// ```
///
/// ## Architecture
///
/// ```
/// ┌─────────────────────────────────────────────────────────────┐
/// │                      BeeVerse App                            │
/// │                   (SwiftUI / UIKit)                         │
/// ├─────────────────────────────────────────────────────────────┤
/// │                      Kernel                                  │
/// │   ┌─────────┐  ┌─────────┐  ┌─────────┐  ┌─────────┐       │
/// │   │/identity│  │ /vault  │  │ /wallet │  │ /nostr  │       │
/// │   │(derived)│  │(encrypt)│  │(Bitcoin)│  │(social) │       │
/// │   └─────────┘  └─────────┘  └─────────┘  └─────────┘       │
/// ├─────────────────────────────────────────────────────────────┤
/// │                    MasterKey                                 │
/// │           One seed → All identities                         │
/// │      Bitcoin │ Nostr │ WireGuard │ Mobi                     │
/// ├─────────────────────────────────────────────────────────────┤
/// │                   Nine S Core                                │
/// │            Scroll │ Namespace │ Kernel                       │
/// │         5 operations │ Path routing │ Composition            │
/// └─────────────────────────────────────────────────────────────┘
/// ```

@_exported import NineSCore
@_exported import BeeVerseSecurity
@_exported import BeeVerseWallet
@_exported import BeeVerseComms

/// BeeVerse version.
public let beeVerseVersion = "0.1.0"

// MARK: - BeeVerse

/// The BeeVerse sovereign computing stack.
public enum BeeVerse {
    /// Create a new BeeVerse stack with a fresh identity.
    ///
    /// - Parameter dataDirectory: Where to store encrypted data.
    /// - Returns: Tuple of (kernel, masterKey, mnemonic for backup).
    public static func create(
        dataDirectory: URL,
        network: Network = .mainnet
    ) async throws -> (kernel: Kernel, master: MasterKey, mnemonic: String) {
        try await createSecurityStack(
            mnemonic: nil,
            dataDirectory: dataDirectory,
            network: network
        )
    }

    /// Restore a BeeVerse stack from existing mnemonic.
    ///
    /// - Parameters:
    ///   - mnemonic: The BIP-39 mnemonic phrase.
    ///   - dataDirectory: Where to store encrypted data.
    /// - Returns: Tuple of (kernel, masterKey).
    public static func restore(
        mnemonic: String,
        dataDirectory: URL,
        network: Network = .mainnet
    ) async throws -> (kernel: Kernel, master: MasterKey) {
        try await restoreSecurityStack(
            mnemonic: mnemonic,
            dataDirectory: dataDirectory,
            network: network
        )
    }

    /// Create a fully-configured BeeVerse stack with all layers.
    ///
    /// Includes:
    /// - `/identity` - Seed-derived identities
    /// - `/vault` - Encrypted storage
    /// - `/wallet` - Bitcoin/Lightning (mock by default)
    /// - `/nostr` - Social/messaging
    /// - `/memory` - Ephemeral storage
    public static func createFull(
        dataDirectory: URL,
        mnemonic: String? = nil,
        network: Network = .mainnet,
        nostrRelays: [String] = []
    ) async throws -> BeeVerseStack {
        // Create base security stack
        let master: MasterKey
        let returnMnemonic: String

        if let existing = mnemonic {
            master = try MasterKey(mnemonic: existing, network: network)
            returnMnemonic = existing
        } else {
            master = try MasterKey.generate(network: network)
            returnMnemonic = master.mnemonic
        }

        // Create kernel
        let kernel = Kernel()

        // Mount security namespaces
        let vaultDir = dataDirectory.appendingPathComponent("vault")
        let vault = try Vault(directory: vaultDir, key: master.seedKey32)
        let identity = IdentityNamespace(masterKey: master)

        await kernel.mount("/identity", identity)
        await kernel.mount("/vault", vault)

        // Mount wallet (mock for now)
        let mockWallet = MockWalletProvider()
        let walletNS = WalletNamespace(provider: mockWallet)
        await kernel.mount("/wallet", walletNS)

        // Mount nostr
        let signer = NostrSigner(masterKey: master)
        let nostrNS = NostrNamespace(signer: signer, relays: nostrRelays)
        await kernel.mount("/nostr", nostrNS)

        // Mount memory for ephemeral data
        await kernel.mount("/memory", MemoryNamespace())

        return BeeVerseStack(
            kernel: kernel,
            master: master,
            mnemonic: returnMnemonic,
            vault: vault
        )
    }
}

// MARK: - BeeVerseStack

/// The complete BeeVerse stack.
public struct BeeVerseStack: Sendable {
    /// The kernel with all namespaces mounted.
    public let kernel: Kernel

    /// The master key (handle with care!).
    public let master: MasterKey

    /// The mnemonic phrase (for initial backup only).
    public let mnemonic: String

    /// Direct access to vault for lock/unlock.
    public let vault: Vault

    /// Convenience: Current user's npub.
    public var npub: String {
        master.npub
    }

    /// Convenience: Current user's mobi display format.
    public var mobi: String {
        master.mobi.displayFormat
    }

    /// Lock the vault (clear encryption key from memory).
    public func lock() async {
        await vault.lock()
    }

    /// Unlock the vault with passphrase.
    public func unlock(passphrase: String) async throws {
        try await vault.unlock(passphrase: passphrase)
    }

    /// Close everything and clear sensitive data.
    public func close() async throws {
        try await kernel.close()
        master.zeroize()
    }
}

// MARK: - App Lifecycle Helpers

extension BeeVerse {
    /// Check if a BeeVerse installation exists at the given directory.
    public static func exists(at dataDirectory: URL) -> Bool {
        let vaultDir = dataDirectory.appendingPathComponent("vault")
        return FileManager.default.fileExists(atPath: vaultDir.path)
    }

    /// Wipe all BeeVerse data at the given directory.
    ///
    /// WARNING: This is irreversible! User must have their mnemonic backed up.
    public static func wipe(at dataDirectory: URL) throws {
        try FileManager.default.removeItem(at: dataDirectory)
    }
}
