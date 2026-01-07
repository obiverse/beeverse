// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # IdentityNamespace - Seed-Derived Identity as Paths
///
/// The IdentityNamespace exposes all seed-derived identities via the Nine S
/// path interface. All data is read-only (derived deterministically from seed).
///
/// ## Paths
///
/// ```
/// /npub        → Nostr public key (bech32 + hex)
/// /nsec        → Nostr private key (bech32, for export)
/// /hex         → Raw hex public key
/// /mobi        → Mobinumber (all formats)
/// /fingerprint → First 8 chars of pubkey (visual verification)
/// /bitcoin     → Bitcoin xpub and derived addresses
/// /wireguard   → WireGuard keys (base64)
/// ```
///
/// ## Usage
///
/// ```swift
/// let identity = IdentityNamespace(masterKey: master)
/// kernel.mount("/identity", identity)
///
/// let npub = try await kernel.read("/identity/npub")
/// print(npub?.data["npub"]?.stringValue)  // "npub1..."
/// ```

import Foundation
import NineSCore

// MARK: - IdentityNamespace

/// Read-only namespace exposing seed-derived identities.
public actor IdentityNamespace: Namespace {
    /// The master key source.
    private let masterKey: MasterKey

    /// Whether the namespace is closed.
    private var isClosed = false

    /// Watch continuations.
    private var watchers: [String: [AsyncStream<Scroll>.Continuation]] = [:]

    /// Create an identity namespace from a master key.
    public init(masterKey: MasterKey) {
        self.masterKey = masterKey
    }

    // MARK: - Namespace Implementation

    public func read(_ path: String) async throws -> Scroll? {
        guard !isClosed else { throw NineError.closed }

        let normalized = NinePath.normalize(path)

        switch normalized {
        case "/npub", "/nostr/npub":
            return makeScroll(path: normalized, data: [
                "npub": .string(masterKey.npub),
                "hex": .string(masterKey.nostrPublicKeyHex)
            ], schema: "identity/npub@v1")

        case "/nsec", "/nostr/nsec":
            return makeScroll(path: normalized, data: [
                "nsec": .string(masterKey.nsec)
            ], schema: "identity/nsec@v1")

        case "/hex", "/nostr/hex":
            return makeScroll(path: normalized, data: [
                "public": .string(masterKey.nostrPublicKeyHex),
                "private": .string(masterKey.nostrPrivateKeyHex)
            ], schema: "identity/hex@v1")

        case "/mobi":
            let mobi = masterKey.mobi
            return makeScroll(path: normalized, data: [
                "display": .string(mobi.displayFormat),
                "extended": .string(mobi.extendedFormat),
                "long": .string(mobi.longFormat),
                "full": .string(mobi.full)
            ], schema: "identity/mobi@v1")

        case "/fingerprint":
            let fp = String(masterKey.nostrPublicKeyHex.prefix(8))
            return makeScroll(path: normalized, data: [
                "fingerprint": .string(fp)
            ], schema: "identity/fingerprint@v1")

        case "/bitcoin", "/bitcoin/xpub":
            return makeScroll(path: normalized, data: [
                "xpub": .string(masterKey.bitcoinXpub),
                "network": .string(masterKey.network.rawValue)
            ], schema: "identity/bitcoin@v1")

        case "/wireguard":
            return makeScroll(path: normalized, data: [
                "privateKey": .string(masterKey.wireGuardPrivateKeyBase64),
                "publicKey": .string(masterKey.wireGuardPublicKeyBase64)
            ], schema: "identity/wireguard@v1")

        case "/":
            // List all available identity paths
            return makeScroll(path: normalized, data: [
                "paths": .array([
                    .string("/npub"),
                    .string("/nsec"),
                    .string("/hex"),
                    .string("/mobi"),
                    .string("/fingerprint"),
                    .string("/bitcoin"),
                    .string("/wireguard")
                ])
            ], schema: "identity/index@v1")

        default:
            // Check for bitcoin address derivation: /bitcoin/receive/0
            if normalized.hasPrefix("/bitcoin/receive/") {
                let indexStr = String(normalized.dropFirst("/bitcoin/receive/".count))
                if let index = UInt32(indexStr),
                   let pubKey = masterKey.deriveReceiveKey(at: index) {
                    return makeScroll(path: normalized, data: [
                        "publicKey": .string(pubKey.hexEncodedString()),
                        "index": .int(Int64(index)),
                        "type": .string("receive")
                    ], schema: "identity/bitcoin/address@v1")
                }
            }

            if normalized.hasPrefix("/bitcoin/change/") {
                let indexStr = String(normalized.dropFirst("/bitcoin/change/".count))
                if let index = UInt32(indexStr),
                   let pubKey = masterKey.deriveChangeKey(at: index) {
                    return makeScroll(path: normalized, data: [
                        "publicKey": .string(pubKey.hexEncodedString()),
                        "index": .int(Int64(index)),
                        "type": .string("change")
                    ], schema: "identity/bitcoin/address@v1")
                }
            }

            // Check for config derivation: /config/0
            if normalized.hasPrefix("/config/") {
                let indexStr = String(normalized.dropFirst("/config/".count))
                if let index = UInt32(indexStr) {
                    let configKey = masterKey.deriveConfigKey(at: index)
                    return makeScroll(path: normalized, data: [
                        "key": .string(configKey.hexEncodedString()),
                        "index": .int(Int64(index))
                    ], schema: "identity/config@v1")
                }
            }

            return nil
        }
    }

    public func write(_ path: String, data: ScrollData, meta: Meta?) async throws -> Scroll {
        // Identity namespace is read-only
        throw NineError.permissionDenied("Identity namespace is read-only")
    }

    public func list(_ prefix: String) async throws -> [String] {
        guard !isClosed else { throw NineError.closed }

        let allPaths = [
            "/npub",
            "/nsec",
            "/hex",
            "/mobi",
            "/fingerprint",
            "/bitcoin",
            "/wireguard"
        ]

        let normalized = NinePath.normalize(prefix)
        return allPaths.filter { NinePath.hasPrefix($0, prefix: normalized) }
    }

    public func watch(_ pattern: String) -> AsyncStream<Scroll> {
        // Identity is immutable, so watch just returns current values once
        AsyncStream { continuation in
            Task {
                // Emit current values that match pattern
                let paths = try? await self.list("/")
                for path in paths ?? [] {
                    if NinePath.matches(path, pattern: pattern) {
                        if let scroll = try? await self.read(path) {
                            continuation.yield(scroll)
                        }
                    }
                }
                // Identity doesn't change, so we can finish
                // (but keep stream open for protocol compliance)
            }
        }
    }

    public func close() async throws {
        guard !isClosed else { return }
        isClosed = true

        // Close watchers
        for (_, continuations) in watchers {
            for continuation in continuations {
                continuation.finish()
            }
        }
        watchers.removeAll()
    }

    // MARK: - Helpers

    private func makeScroll(path: String, data: [String: ScrollData], schema: String) -> Scroll {
        Scroll(
            key: path,
            data: .object(data),
            meta: Meta(schema: schema, version: 1)
        )
    }
}
