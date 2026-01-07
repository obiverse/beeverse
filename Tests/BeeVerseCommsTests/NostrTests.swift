// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

import XCTest
@testable import BeeVerseComms
@testable import BeeVerseSecurity

final class NostrTests: XCTestCase {

    let testMnemonic = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"

    func testNostrSignerCreation() async throws {
        let master = try MasterKey(mnemonic: testMnemonic)
        let signer = NostrSigner(masterKey: master)

        let pubkey = await signer.publicKeyHex
        let npub = await signer.npub

        XCTAssertEqual(pubkey.count, 64)
        XCTAssertTrue(npub.hasPrefix("npub1"))
    }

    func testNostrEventCreation() async throws {
        let master = try MasterKey(mnemonic: testMnemonic)
        let signer = NostrSigner(masterKey: master)

        let event = try await signer.createEvent(
            kind: 1,
            content: "Hello, Nostr!",
            tags: [["t", "test"]]
        )

        XCTAssertEqual(event.kind, 1)
        XCTAssertEqual(event.content, "Hello, Nostr!")
        XCTAssertEqual(event.pubkey, master.nostrPublicKeyHex)

        // Event ID should be 64 hex chars
        XCTAssertEqual(event.id.count, 64)

        // Signature should be 128 hex chars (64 bytes)
        XCTAssertEqual(event.sig.count, 128)
    }

    func testNostrNamespaceRead() async throws {
        let master = try MasterKey(mnemonic: testMnemonic)
        let signer = NostrSigner(masterKey: master)
        let nostr = NostrNamespace(signer: signer, relays: ["wss://relay.example.com"])

        // Read profile
        let profile = try await nostr.read("/profile")
        XCTAssertNotNil(profile)
        XCTAssertEqual(profile?.data["pubkey"]?.stringValue, master.nostrPublicKeyHex)

        // Read relays
        let relays = try await nostr.read("/relays")
        XCTAssertNotNil(relays)
        XCTAssertEqual(relays?.data["relays"]?.arrayValue?.count, 1)
    }

    func testNostrNamespacePublish() async throws {
        let master = try MasterKey(mnemonic: testMnemonic)
        let signer = NostrSigner(masterKey: master)
        let nostr = NostrNamespace(signer: signer, relays: [])

        let result = try await nostr.write("/publish", data: [
            "kind": .int(1),
            "content": .string("Test note"),
            "tags": .array([])
        ], meta: nil)

        XCTAssertNotNil(result.data["id"]?.stringValue)
        XCTAssertNotNil(result.data["sig"]?.stringValue)
        XCTAssertEqual(result.data["kind"]?.intValue, 1)
    }

    func testNostrEventStructure() {
        let event = NostrEvent(
            id: "abc123",
            pubkey: "def456",
            created_at: 1234567890,
            kind: 1,
            tags: [["p", "recipient"]],
            content: "Hello",
            sig: "signature"
        )

        XCTAssertEqual(event.id, "abc123")
        XCTAssertEqual(event.pubkey, "def456")
        XCTAssertEqual(event.kind, 1)
        XCTAssertEqual(event.content, "Hello")
    }
}
