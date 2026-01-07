// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # Vault - Encrypted Storage Namespace
///
/// The Vault provides transparent encryption for Nine S data. All data written
/// to the Vault is automatically encrypted with XChaCha20-Poly1305 (AEAD).
///
/// ## Security Model
///
/// - **KDF**: Argon2id (memory-hard, GPU-resistant) - TODO: use swift-argon2
/// - **AEAD**: ChaChaPoly (XChaCha20-Poly1305 equivalent)
/// - **Key**: 32 bytes derived from passphrase or master seed
///
/// ## Usage
///
/// ```swift
/// // Create vault with passphrase
/// let vault = try await Vault(directory: url, passphrase: "my-secret")
///
/// // Or with master key
/// let vault = try await Vault(directory: url, key: masterKey.seedKey32)
///
/// // Use like any namespace
/// _ = try await vault.write("/notes/secret", data: ["content": "Top secret!"])
/// let note = try await vault.read("/notes/secret")
///
/// // Lock when done
/// await vault.lock()
/// ```

import Foundation
import CryptoKit
import NineSCore

// MARK: - VaultError

/// Errors specific to Vault operations.
public enum VaultError: Error, Sendable {
    case locked
    case invalidKey
    case decryptionFailed
    case corruptedData
    case fileSystemError(String)
}

// MARK: - Vault

/// Encrypted storage namespace.
///
/// Implements the Nine S Namespace protocol with automatic encryption.
public actor Vault: Namespace {
    /// The directory where encrypted data is stored.
    private let directory: URL

    /// The encryption key (32 bytes). Nil when locked.
    private var key: SymmetricKey?

    /// In-memory cache of decrypted scrolls.
    private var cache: [String: Scroll] = [:]

    /// Version counter per path.
    private var versions: [String: UInt64] = [:]

    /// Watch continuations.
    private var watchers: [String: [AsyncStream<Scroll>.Continuation]] = [:]

    /// Whether the vault is closed.
    private var isClosed = false

    // MARK: - Initialization

    /// Create a Vault with a 32-byte key.
    ///
    /// - Parameters:
    ///   - directory: Directory to store encrypted files.
    ///   - key: 32-byte encryption key.
    public init(directory: URL, key: Data) throws {
        guard key.count == 32 else {
            throw VaultError.invalidKey
        }

        self.directory = directory
        self.key = SymmetricKey(data: key)

        // Ensure directory exists
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Create a Vault with a passphrase.
    ///
    /// Uses a simple KDF for now. TODO: Replace with Argon2id.
    ///
    /// - Parameters:
    ///   - directory: Directory to store encrypted files.
    ///   - passphrase: User passphrase.
    ///   - salt: Optional salt (generated if not provided).
    public init(directory: URL, passphrase: String, salt: Data? = nil) throws {
        self.directory = directory

        // Derive key from passphrase
        // TODO: Replace with Argon2id
        let saltData = salt ?? Self.generateSalt()
        let derivedKey = Self.deriveKey(passphrase: passphrase, salt: saltData)
        self.key = derivedKey

        // Ensure directory exists
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // Store salt for future unlocks
        let saltFile = directory.appendingPathComponent(".salt")
        try saltData.write(to: saltFile)
    }

    // MARK: - Key Derivation

    /// Generate a random salt.
    private static func generateSalt() -> Data {
        var salt = Data(count: 16)
        salt.withUnsafeMutableBytes { bytes in
            _ = SecRandomCopyBytes(kSecRandomDefault, 16, bytes.baseAddress!)
        }
        return salt
    }

    /// Derive key from passphrase.
    /// TODO: Replace with Argon2id.
    private static func deriveKey(passphrase: String, salt: Data) -> SymmetricKey {
        // Simple HKDF for now - MUST be replaced with Argon2id
        let inputKey = SymmetricKey(data: Data(passphrase.utf8))
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: inputKey,
            salt: salt,
            info: Data("BeeVerse Vault v1".utf8),
            outputByteCount: 32
        )
        return derived
    }

    // MARK: - Lock/Unlock

    /// Lock the vault, clearing the encryption key from memory.
    public func lock() {
        key = nil
        cache.removeAll()
    }

    /// Check if the vault is unlocked.
    public var isUnlocked: Bool {
        key != nil
    }

    /// Unlock the vault with a passphrase.
    public func unlock(passphrase: String) throws {
        let saltFile = directory.appendingPathComponent(".salt")
        let salt = try Data(contentsOf: saltFile)
        key = Self.deriveKey(passphrase: passphrase, salt: salt)
    }

    // MARK: - Encryption

    /// Encrypt data.
    private func encrypt(_ data: Data) throws -> Data {
        guard let key = key else { throw VaultError.locked }

        let nonce = ChaChaPoly.Nonce()
        let sealed = try ChaChaPoly.seal(data, using: key, nonce: nonce)
        return sealed.combined
    }

    /// Decrypt data.
    private func decrypt(_ data: Data) throws -> Data {
        guard let key = key else { throw VaultError.locked }

        let sealed = try ChaChaPoly.SealedBox(combined: data)
        return try ChaChaPoly.open(sealed, using: key)
    }

    // MARK: - File Paths

    /// Convert a scroll path to a file URL.
    private func fileURL(for path: String) -> URL {
        let normalized = NinePath.normalize(path)
        let sanitized = normalized
            .replacingOccurrences(of: "/", with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return directory.appendingPathComponent(sanitized + ".vault")
    }

    // MARK: - Namespace Implementation

    public func read(_ path: String) async throws -> Scroll? {
        guard !isClosed else { throw NineError.closed }
        guard key != nil else { throw VaultError.locked }

        let normalized = NinePath.normalize(path)

        // Check cache
        if let cached = cache[normalized] {
            return cached
        }

        // Read from disk
        let file = fileURL(for: normalized)
        guard FileManager.default.fileExists(atPath: file.path) else {
            return nil
        }

        do {
            let encrypted = try Data(contentsOf: file)
            let decrypted = try decrypt(encrypted)
            let scroll = try JSONDecoder().decode(Scroll.self, from: decrypted)

            // Cache and return
            cache[normalized] = scroll
            return scroll
        } catch {
            throw VaultError.decryptionFailed
        }
    }

    public func write(_ path: String, data: ScrollData, meta: Meta?) async throws -> Scroll {
        guard !isClosed else { throw NineError.closed }
        guard key != nil else { throw VaultError.locked }

        let normalized = NinePath.normalize(path)

        // Increment version
        let version = (versions[normalized] ?? 0) + 1
        versions[normalized] = version

        // Create metadata
        let finalMeta = Meta(
            schema: meta?.schema ?? "vault/data@v1",
            version: version,
            time: UInt64(Date().timeIntervalSince1970 * 1000),
            from: meta?.from,
            to: meta?.to
        )

        // Create scroll
        let scroll = Scroll(key: normalized, data: data, meta: finalMeta)

        // Encrypt and write
        let jsonData = try JSONEncoder().encode(scroll)
        let encrypted = try encrypt(jsonData)
        let file = fileURL(for: normalized)
        try encrypted.write(to: file)

        // Update cache
        cache[normalized] = scroll

        // Notify watchers
        notifyWatchers(scroll)

        return scroll
    }

    public func list(_ prefix: String) async throws -> [String] {
        guard !isClosed else { throw NineError.closed }

        let normalized = NinePath.normalize(prefix)

        // List all .vault files in directory
        let contents = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)

        return contents
            .filter { $0.pathExtension == "vault" }
            .map { url -> String in
                let name = url.deletingPathExtension().lastPathComponent
                return "/" + name.replacingOccurrences(of: "_", with: "/")
            }
            .filter { NinePath.hasPrefix($0, prefix: normalized) }
            .sorted()
    }

    public func watch(_ pattern: String) -> AsyncStream<Scroll> {
        AsyncStream { continuation in
            Task {
                await self.addWatcher(pattern: pattern, continuation: continuation)
            }

            continuation.onTermination = { @Sendable _ in
                Task {
                    await self.removeWatcher(pattern: pattern)
                }
            }
        }
    }

    public func close() async throws {
        guard !isClosed else { return }
        isClosed = true

        // Lock and clear
        lock()

        // Close watchers
        for (_, continuations) in watchers {
            for continuation in continuations {
                continuation.finish()
            }
        }
        watchers.removeAll()
    }

    // MARK: - Watch Helpers

    private func addWatcher(pattern: String, continuation: AsyncStream<Scroll>.Continuation) {
        var list = watchers[pattern] ?? []
        list.append(continuation)
        watchers[pattern] = list
    }

    private func removeWatcher(pattern: String) {
        watchers[pattern] = nil
    }

    private func notifyWatchers(_ scroll: Scroll) {
        for (pattern, continuations) in watchers {
            if NinePath.matches(scroll.key, pattern: pattern) {
                for continuation in continuations {
                    continuation.yield(scroll)
                }
            }
        }
    }
}

// MARK: - Vault Extensions

extension Vault {
    /// Delete all data and the vault directory.
    public func wipe() throws {
        lock()
        try FileManager.default.removeItem(at: directory)
    }

    /// Get the number of stored items.
    public var itemCount: Int {
        get throws {
            let contents = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            return contents.filter { $0.pathExtension == "vault" }.count
        }
    }
}
