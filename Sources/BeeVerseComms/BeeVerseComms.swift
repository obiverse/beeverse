// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # BeeVerse Comms - Layer 3
///
/// Communication layer for sovereign messaging:
///
/// - **Nostr**: Decentralized social/messaging protocol
/// - **Relay Management**: Connect to Nostr relays
/// - **NIP-44 Encryption**: End-to-end encrypted DMs
///
/// ## Architecture
///
/// ```
/// ┌─────────────────────────────────────────┐
/// │           NostrNamespace                 │
/// │    /nostr/events, /nostr/profile, ...   │
/// ├─────────────────────────────────────────┤
/// │           NostrSigner                    │
/// │    Schnorr signing, NIP-44 encrypt      │
/// ├─────────────────────────────────────────┤
/// │           RelayPool                      │
/// │    WebSocket connections to relays       │
/// └─────────────────────────────────────────┘
/// ```
///
/// ## Usage
///
/// ```swift
/// let signer = NostrSigner(masterKey: master)
/// let nostr = NostrNamespace(signer: signer, relays: ["wss://relay.damus.io"])
///
/// kernel.mount("/nostr", nostr)
///
/// // Publish a note
/// _ = try await kernel.write("/nostr/publish", data: [
///     "kind": 1,
///     "content": "Hello Nostr from BeeVerse!"
/// ])
///
/// // Read profile
/// let profile = try await kernel.read("/nostr/profile/\(npub)")
/// ```

@_exported import NineSCore
@_exported import BeeVerseSecurity

/// BeeVerse Comms version.
public let beeVerseCommsVersion = "0.1.0"

// MARK: - NostrEvent

/// A Nostr event.
public struct NostrEvent: Sendable, Codable, Identifiable {
    public let id: String
    public let pubkey: String
    public let created_at: UInt64
    public let kind: Int
    public let tags: [[String]]
    public let content: String
    public let sig: String

    public init(
        id: String,
        pubkey: String,
        created_at: UInt64,
        kind: Int,
        tags: [[String]],
        content: String,
        sig: String
    ) {
        self.id = id
        self.pubkey = pubkey
        self.created_at = created_at
        self.kind = kind
        self.tags = tags
        self.content = content
        self.sig = sig
    }
}

// MARK: - NostrSigner

/// Signs Nostr events using the MasterKey.
public actor NostrSigner {
    private let masterKey: MasterKey

    public init(masterKey: MasterKey) {
        self.masterKey = masterKey
    }

    /// The signer's public key (hex).
    public var publicKeyHex: String {
        masterKey.nostrPublicKeyHex
    }

    /// The signer's npub.
    public var npub: String {
        masterKey.npub
    }

    /// Sign a message hash.
    public func sign(_ hash: Data) throws -> Data {
        try masterKey.signSchnorr(hash)
    }

    /// Create and sign a Nostr event.
    public func createEvent(kind: Int, content: String, tags: [[String]] = []) throws -> NostrEvent {
        let pubkey = masterKey.nostrPublicKeyHex
        let created_at = UInt64(Date().timeIntervalSince1970)

        // Compute event ID (SHA256 of serialized event)
        let serialized = serializeForId(pubkey: pubkey, created_at: created_at, kind: kind, tags: tags, content: content)
        let idData = sha256(serialized)
        let id = idData.hexEncodedString()

        // Sign the ID
        let sig = try masterKey.signSchnorr(idData)

        return NostrEvent(
            id: id,
            pubkey: pubkey,
            created_at: created_at,
            kind: kind,
            tags: tags,
            content: content,
            sig: sig.hexEncodedString()
        )
    }

    private func serializeForId(pubkey: String, created_at: UInt64, kind: Int, tags: [[String]], content: String) -> Data {
        // [0, pubkey, created_at, kind, tags, content]
        let json: [Any] = [0, pubkey, created_at, kind, tags, content]
        let data = try? JSONSerialization.data(withJSONObject: json)
        return data ?? Data()
    }

    private func sha256(_ data: Data) -> Data {
        var hash = [UInt8](repeating: 0, count: 32)
        data.withUnsafeBytes { bytes in
            _ = CC_SHA256(bytes.baseAddress, CC_LONG(data.count), &hash)
        }
        return Data(hash)
    }
}

// MARK: - CommonCrypto Import

import CommonCrypto

// MARK: - NostrNamespace

/// Nostr as a Nine S namespace.
///
/// Paths:
/// - `/profile` - Current user's profile
/// - `/profile/{npub}` - Another user's profile
/// - `/events` - List recent events
/// - `/publish` - Write to publish event
/// - `/relays` - Connected relays
public actor NostrNamespace: Namespace {
    private let signer: NostrSigner
    private let relays: [String]
    private var isClosed = false

    public init(signer: NostrSigner, relays: [String] = []) {
        self.signer = signer
        self.relays = relays
    }

    public func read(_ path: String) async throws -> Scroll? {
        guard !isClosed else { throw NineError.closed }

        let normalized = NinePath.normalize(path)

        switch normalized {
        case "/profile":
            return Scroll(
                key: normalized,
                [
                    "npub": .string(await signer.npub),
                    "pubkey": .string(await signer.publicKeyHex)
                ],
                meta: Meta(schema: "nostr/profile@v1")
            )

        case "/relays":
            return Scroll(
                key: normalized,
                ["relays": .array(relays.map { .string($0) })],
                meta: Meta(schema: "nostr/relays@v1")
            )

        default:
            return nil
        }
    }

    public func write(_ path: String, data: ScrollData, meta: Meta?) async throws -> Scroll {
        guard !isClosed else { throw NineError.closed }

        let normalized = NinePath.normalize(path)

        switch normalized {
        case "/publish":
            guard let kind = data["kind"]?.intValue,
                  let content = data["content"]?.stringValue else {
                throw NineError.invalidData("Missing kind or content")
            }

            let tags = data["tags"]?.arrayValue?.compactMap { tag -> [String]? in
                tag.arrayValue?.compactMap { $0.stringValue }
            } ?? []

            let event = try await signer.createEvent(kind: Int(kind), content: content, tags: tags)

            // TODO: Actually publish to relays

            return Scroll(
                key: normalized,
                [
                    "id": .string(event.id),
                    "pubkey": .string(event.pubkey),
                    "kind": .int(Int64(event.kind)),
                    "created_at": .int(Int64(event.created_at)),
                    "sig": .string(event.sig)
                ],
                meta: Meta(schema: "nostr/event@v1")
            )

        default:
            throw NineError.notFound("Unknown write path: \(path)")
        }
    }

    public func list(_ prefix: String) async throws -> [String] {
        ["/profile", "/relays", "/publish"]
    }

    public func watch(_ pattern: String) -> AsyncStream<Scroll> {
        AsyncStream { _ in }
    }

    public func close() async throws {
        isClosed = true
    }
}
