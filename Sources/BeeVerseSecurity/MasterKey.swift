// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # MasterKey - One Seed, All Keys
///
/// The MasterKey is the root of sovereignty. From a single BIP-39 mnemonic,
/// all identity keys are deterministically derived:
///
/// - **Bitcoin**: BIP-84 Native SegWit (bc1...)
/// - **Nostr**: NIP-06 identity key
/// - **WireGuard**: Curve25519 VPN keys
/// - **Mobi**: Human-readable identifier
///
/// > "Same mnemonic, same keys. Always. Forever."
///
/// ## Security Model
///
/// The MasterKey holds sensitive cryptographic material. Best practices:
///
/// 1. Create only when needed
/// 2. Call `zeroize()` when done
/// 3. Never persist the mnemonic unencrypted
/// 4. Use Secure Enclave for signing when possible

import Foundation
import CryptoKit
import secp256k1
import WalletKit

// MARK: - Derivation Paths

/// Standard derivation paths for BeeVerse identities.
public enum DerivationPath {
    /// BIP-84 Bitcoin mainnet: m/84'/0'/0'
    public static let bitcoinMainnet = "m/84'/0'/0'"

    /// BIP-84 Bitcoin testnet: m/84'/1'/0'
    public static let bitcoinTestnet = "m/84'/1'/0'"

    /// NIP-06 Nostr: m/44'/1237'/0'/0/0
    public static let nostr = "m/44'/1237'/0'/0/0"

    /// WireGuard VPN: m/44'/9999'/0'/0/0
    public static let wireGuard = "m/44'/9999'/0'/0/0"

    /// Config derivation: m/44'/8888'/0'/0/INDEX
    public static func config(index: UInt32) -> String {
        "m/44'/8888'/0'/0/\(index)"
    }
}

// MARK: - Network

/// Bitcoin network type.
public enum Network: String, Sendable {
    case mainnet
    case testnet

    var coinType: UInt32 {
        switch self {
        case .mainnet: return 0
        case .testnet: return 1
        }
    }
}

// MARK: - MasterKey

/// The sovereign identity root.
///
/// All keys are derived deterministically from the BIP-39 mnemonic.
/// The same mnemonic will always produce the same keys.
///
/// ## Example
///
/// ```swift
/// // Generate new wallet
/// let master = try MasterKey.generate()
/// print("Backup: \(master.mnemonic)")
///
/// // Or restore from mnemonic
/// let master = try MasterKey(mnemonic: "abandon abandon ... about")
///
/// // Access derived keys
/// print("Nostr: \(master.npub)")
/// print("Mobi: \(master.mobi.displayFormat)")
/// print("Bitcoin xpub: \(master.bitcoinXpub)")
///
/// // Clean up
/// master.zeroize()
/// ```
public final class MasterKey: @unchecked Sendable {
    // MARK: - Properties

    /// The BIP-39 mnemonic phrase (12 or 24 words).
    public private(set) var mnemonic: String

    /// The raw 64-byte seed derived from mnemonic.
    private var seed: Data

    /// The HD wallet root.
    private var hdWallet: HDWallet

    /// The network (mainnet or testnet).
    public let network: Network

    // MARK: - Cached Keys (lazy)

    private var _nostrPrivateKey: Data?
    private var _nostrPublicKey: Data?
    private var _bitcoinXpub: String?
    private var _mobi: Mobi?

    // MARK: - Initialization

    /// Create a MasterKey from a BIP-39 mnemonic.
    ///
    /// - Parameters:
    ///   - mnemonic: The 12 or 24 word mnemonic phrase.
    ///   - passphrase: Optional BIP-39 passphrase for extra security.
    ///   - network: Bitcoin network (mainnet or testnet).
    /// - Throws: If the mnemonic is invalid.
    public init(
        mnemonic: String,
        passphrase: String = "",
        network: Network = .mainnet
    ) throws {
        // Normalize mnemonic
        let normalized = mnemonic
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        // Validate word count
        let wordCount = normalized.components(separatedBy: " ").count
        guard wordCount == 12 || wordCount == 24 else {
            throw MasterKeyError.invalidMnemonic("Expected 12 or 24 words, got \(wordCount)")
        }

        // Create HD wallet (validates mnemonic internally)
        guard let wallet = HDWallet(mnemonic: normalized, passphrase: passphrase) else {
            throw MasterKeyError.invalidMnemonic("Invalid BIP-39 mnemonic")
        }

        self.mnemonic = normalized
        self.seed = wallet.seed
        self.hdWallet = wallet
        self.network = network
    }

    /// Generate a new random MasterKey.
    ///
    /// - Parameters:
    ///   - strength: Entropy strength (128 for 12 words, 256 for 24 words).
    ///   - network: Bitcoin network.
    /// - Returns: A new MasterKey with random mnemonic.
    public static func generate(
        strength: Int = 256,
        network: Network = .mainnet
    ) throws -> MasterKey {
        guard let wallet = HDWallet(strength: strength) else {
            throw MasterKeyError.generationFailed
        }
        return try MasterKey(mnemonic: wallet.mnemonic, network: network)
    }

    // MARK: - Nostr Keys (NIP-06)

    /// Nostr private key (32 bytes).
    public var nostrPrivateKey: Data {
        if let cached = _nostrPrivateKey {
            return cached
        }

        let derived = hdWallet.derived(at: DerivationPath.nostr)
        _nostrPrivateKey = derived?.privateKey?.data ?? Data()
        return _nostrPrivateKey!
    }

    /// Nostr private key as hex string.
    public var nostrPrivateKeyHex: String {
        nostrPrivateKey.hexEncodedString()
    }

    /// Nostr public key (32 bytes, x-only).
    public var nostrPublicKey: Data {
        if let cached = _nostrPublicKey {
            return cached
        }

        // Derive x-only public key using secp256k1
        let privateKeyBytes = [UInt8](nostrPrivateKey)
        guard let secretKey = try? secp256k1.Signing.PrivateKey(dataRepresentation: privateKeyBytes) else {
            _nostrPublicKey = Data()
            return _nostrPublicKey!
        }

        // Get x-only public key (32 bytes)
        let xOnlyKey = secretKey.publicKey.xonly
        _nostrPublicKey = xOnlyKey.dataRepresentation
        return _nostrPublicKey!
    }

    /// Nostr public key as hex string.
    public var nostrPublicKeyHex: String {
        nostrPublicKey.hexEncodedString()
    }

    /// Nostr public key in bech32 format (npub1...).
    public var npub: String {
        Bech32.encode(hrp: "npub", data: nostrPublicKey)
    }

    /// Nostr private key in bech32 format (nsec1...).
    public var nsec: String {
        Bech32.encode(hrp: "nsec", data: nostrPrivateKey)
    }

    // MARK: - Bitcoin Keys (BIP-84)

    /// Bitcoin extended public key for watch-only wallets.
    public var bitcoinXpub: String {
        if let cached = _bitcoinXpub {
            return cached
        }

        let path = network == .mainnet ? DerivationPath.bitcoinMainnet : DerivationPath.bitcoinTestnet
        let derived = hdWallet.derived(at: path)
        _bitcoinXpub = derived?.extendedPublicKey ?? ""
        return _bitcoinXpub!
    }

    /// Derive a Bitcoin receive address key at index.
    public func deriveReceiveKey(at index: UInt32) -> Data? {
        let path = network == .mainnet ? DerivationPath.bitcoinMainnet : DerivationPath.bitcoinTestnet
        let fullPath = "\(path)/0/\(index)"
        return hdWallet.derived(at: fullPath)?.publicKey?.data
    }

    /// Derive a Bitcoin change address key at index.
    public func deriveChangeKey(at index: UInt32) -> Data? {
        let path = network == .mainnet ? DerivationPath.bitcoinMainnet : DerivationPath.bitcoinTestnet
        let fullPath = "\(path)/1/\(index)"
        return hdWallet.derived(at: fullPath)?.publicKey?.data
    }

    // MARK: - WireGuard Keys (Curve25519)

    /// WireGuard private key (32 bytes, Curve25519 clamped).
    public var wireGuardPrivateKey: Data {
        guard let derived = hdWallet.derived(at: DerivationPath.wireGuard),
              var keyData = derived.privateKey?.data else {
            return Data()
        }

        // Clamp for Curve25519 (RFC 7748)
        var bytes = [UInt8](keyData)
        bytes[0] &= 248
        bytes[31] &= 127
        bytes[31] |= 64

        return Data(bytes)
    }

    /// WireGuard public key (32 bytes).
    public var wireGuardPublicKey: Data {
        let privateKey = wireGuardPrivateKey
        guard !privateKey.isEmpty else { return Data() }

        // Derive X25519 public key
        guard let privKey = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateKey) else {
            return Data()
        }
        return privKey.publicKey.rawRepresentation
    }

    /// WireGuard private key as base64 (for config files).
    public var wireGuardPrivateKeyBase64: String {
        wireGuardPrivateKey.base64EncodedString()
    }

    /// WireGuard public key as base64 (for config files).
    public var wireGuardPublicKeyBase64: String {
        wireGuardPublicKey.base64EncodedString()
    }

    // MARK: - Mobi Identifier

    /// The Mobi identifier derived from Nostr public key.
    public var mobi: Mobi {
        if let cached = _mobi {
            return cached
        }
        _mobi = Mobi(publicKey: nostrPublicKey)
        return _mobi!
    }

    // MARK: - Config Derivation

    /// Derive a configuration key at index.
    ///
    /// Use this to derive deterministic config values for external SDKs
    /// without exposing the master seed.
    ///
    /// - Parameter index: The derivation index.
    /// - Returns: 32-byte derived key.
    public func deriveConfigKey(at index: UInt32) -> Data {
        let path = DerivationPath.config(index: index)
        return hdWallet.derived(at: path)?.privateKey?.data ?? Data()
    }

    // MARK: - Raw Seed Access

    /// Get the first 32 bytes of seed for symmetric encryption.
    ///
    /// Use with extreme caution - this is master key material.
    public var seedKey32: Data {
        Data(seed.prefix(32))
    }

    // MARK: - Signing

    /// Sign a message hash with the Nostr key (Schnorr/BIP-340).
    ///
    /// - Parameter messageHash: 32-byte hash to sign.
    /// - Returns: 64-byte Schnorr signature.
    public func signSchnorr(_ messageHash: Data) throws -> Data {
        guard messageHash.count == 32 else {
            throw MasterKeyError.invalidInput("Message hash must be 32 bytes")
        }

        let privateKeyBytes = [UInt8](nostrPrivateKey)
        guard let secretKey = try? secp256k1.Signing.PrivateKey(dataRepresentation: privateKeyBytes) else {
            throw MasterKeyError.signingFailed
        }

        // Create auxiliary random bytes for BIP-340
        var auxRand = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, 32, &auxRand) == errSecSuccess else {
            throw MasterKeyError.signingFailed
        }

        let signature = try secretKey.schnorr.signature(for: [UInt8](messageHash), auxiliaryRand: auxRand)
        return signature.dataRepresentation
    }

    // MARK: - Security

    /// Securely clear all key material from memory.
    ///
    /// Call this when done with the MasterKey to minimize exposure.
    public func zeroize() {
        // Clear mnemonic
        mnemonic = String(repeating: " ", count: mnemonic.count)

        // Clear seed
        seed.resetBytes(in: 0..<seed.count)

        // Clear cached keys
        _nostrPrivateKey?.resetBytes(in: 0..<(_nostrPrivateKey?.count ?? 0))
        _nostrPrivateKey = nil
        _nostrPublicKey = nil
        _bitcoinXpub = nil
        _mobi = nil
    }

    deinit {
        zeroize()
    }
}

// MARK: - MasterKeyError

/// Errors that can occur with MasterKey operations.
public enum MasterKeyError: Error, Sendable {
    case invalidMnemonic(String)
    case generationFailed
    case derivationFailed(String)
    case signingFailed
    case invalidInput(String)
}

// MARK: - Data Extensions

extension Data {
    /// Convert data to hex string.
    func hexEncodedString() -> String {
        map { String(format: "%02x", $0) }.joined()
    }

    /// Create data from hex string.
    init?(hexString: String) {
        let hex = hexString.dropFirst(hexString.hasPrefix("0x") ? 2 : 0)
        guard hex.count % 2 == 0 else { return nil }

        var data = Data(capacity: hex.count / 2)
        var index = hex.startIndex

        while index < hex.endIndex {
            let nextIndex = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<nextIndex], radix: 16) else { return nil }
            data.append(byte)
            index = nextIndex
        }

        self = data
    }
}
