// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # BeeVerse Security - Layer 1
///
/// The security layer provides the cryptographic foundation for BeeVerse:
///
/// - **MasterKey**: One seed, all keys (BIP-39, BIP-84, NIP-06)
/// - **Mobi**: Human-readable sovereign identity
/// - **Vault**: Encrypted storage namespace
/// - **IdentityNamespace**: Seed-derived identity as paths
///
/// ## Architecture
///
/// ```
/// ┌─────────────────────────────────────────┐
/// │           Application Layer              │
/// ├─────────────────────────────────────────┤
/// │        BeeVerse Security (Layer 1)       │
/// │  ┌─────────┐  ┌───────┐  ┌───────────┐  │
/// │  │MasterKey│  │ Vault │  │  Identity │  │
/// │  │(HD Keys)│  │(AEAD) │  │ Namespace │  │
/// │  └─────────┘  └───────┘  └───────────┘  │
/// ├─────────────────────────────────────────┤
/// │           Nine S Core (Layer 0)          │
/// │        Scroll │ Namespace │ Kernel       │
/// └─────────────────────────────────────────┘
/// ```
///
/// ## Quick Start
///
/// ```swift
/// import BeeVerseSecurity
///
/// // Generate new sovereign identity
/// let master = try MasterKey.generate()
/// print("Backup: \(master.mnemonic)")
///
/// // Access all derived identities
/// print("Nostr: \(master.npub)")
/// print("Mobi: \(master.mobi.displayFormat)")
/// print("Bitcoin: \(master.bitcoinXpub)")
///
/// // Create encrypted vault
/// let vault = try Vault(directory: dataDir, key: master.seedKey32)
///
/// // Mount on kernel
/// let kernel = Kernel()
/// await kernel.mount("/identity", IdentityNamespace(masterKey: master))
/// await kernel.mount("/vault", vault)
///
/// // Use unified interface
/// let npub = try await kernel.read("/identity/npub")
/// _ = try await kernel.write("/vault/secrets/api-key", data: ["key": "sk_..."])
///
/// // Clean up
/// master.zeroize()
/// ```

@_exported import NineSCore
@_exported import Foundation

/// BeeVerse Security version.
public let beeVerseSecurityVersion = "0.1.0"

// MARK: - Convenience Functions

/// Create a complete BeeVerse security stack.
///
/// - Parameters:
///   - mnemonic: BIP-39 mnemonic (generates new if nil).
///   - dataDirectory: Directory for vault storage.
///   - network: Bitcoin network (mainnet/testnet).
/// - Returns: Tuple of (kernel, masterKey, mnemonic).
public func createSecurityStack(
    mnemonic: String? = nil,
    dataDirectory: URL,
    network: Network = .mainnet
) async throws -> (kernel: Kernel, master: MasterKey, mnemonic: String) {
    // Create or restore master key
    let master: MasterKey
    let finalMnemonic: String

    if let existingMnemonic = mnemonic {
        master = try MasterKey(mnemonic: existingMnemonic, network: network)
        finalMnemonic = existingMnemonic
    } else {
        master = try MasterKey.generate(network: network)
        finalMnemonic = master.mnemonic
    }

    // Create kernel
    let kernel = Kernel()

    // Create and mount namespaces
    let vaultDir = dataDirectory.appendingPathComponent("vault")
    let vault = try Vault(directory: vaultDir, key: master.seedKey32)
    let identity = IdentityNamespace(masterKey: master)

    await kernel.mount("/identity", identity)
    await kernel.mount("/vault", vault)
    await kernel.mount("/memory", MemoryNamespace())

    return (kernel, master, finalMnemonic)
}

/// Restore a security stack from mnemonic.
public func restoreSecurityStack(
    mnemonic: String,
    dataDirectory: URL,
    network: Network = .mainnet
) async throws -> (kernel: Kernel, master: MasterKey) {
    let (kernel, master, _) = try await createSecurityStack(
        mnemonic: mnemonic,
        dataDirectory: dataDirectory,
        network: network
    )
    return (kernel, master)
}
