// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

import XCTest
@testable import BeeVerse

final class BeeVerseTests: XCTestCase {

    var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("beeverse-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testBeeVerseCreate() async throws {
        let (kernel, master, mnemonic) = try await BeeVerse.create(
            dataDirectory: tempDir
        )

        // Should have mnemonic
        let words = mnemonic.split(separator: " ")
        XCTAssertEqual(words.count, 24)

        // Should have identity
        XCTAssertTrue(master.npub.hasPrefix("npub1"))
        XCTAssertEqual(master.mobi.full.count, 21)

        // Should be able to read identity via kernel
        let npub = try await kernel.read("/identity/npub")
        XCTAssertNotNil(npub)
        XCTAssertEqual(npub?.data["npub"]?.stringValue, master.npub)

        // Clean up
        master.zeroize()
        try await kernel.close()
    }

    func testBeeVerseRestore() async throws {
        let testMnemonic = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"

        let (kernel, master) = try await BeeVerse.restore(
            mnemonic: testMnemonic,
            dataDirectory: tempDir
        )

        // Should restore same identity
        XCTAssertTrue(master.npub.hasPrefix("npub1"))

        // Verify via kernel
        let identity = try await kernel.read("/identity/npub")
        XCTAssertNotNil(identity)

        master.zeroize()
        try await kernel.close()
    }

    func testBeeVerseFullStack() async throws {
        let stack = try await BeeVerse.createFull(
            dataDirectory: tempDir,
            nostrRelays: ["wss://relay.example.com"]
        )

        // Should have all namespaces mounted
        let identity = try await stack.kernel.read("/identity/npub")
        XCTAssertNotNil(identity)

        let wallet = try await stack.kernel.read("/wallet/status")
        XCTAssertNotNil(wallet)

        let nostr = try await stack.kernel.read("/nostr/profile")
        XCTAssertNotNil(nostr)

        // Write to vault
        _ = try await stack.kernel.write("/vault/test", data: [
            "secret": .string("encrypted data")
        ])

        // Read back
        let secret = try await stack.kernel.read("/vault/test")
        XCTAssertEqual(secret?.data["secret"]?.stringValue, "encrypted data")

        // Convenience accessors
        XCTAssertTrue(stack.npub.hasPrefix("npub1"))
        XCTAssertTrue(stack.mobi.contains("-"))

        try await stack.close()
    }

    func testBeeVerseExists() async throws {
        // Initially doesn't exist
        XCTAssertFalse(BeeVerse.exists(at: tempDir))

        // Create stack
        let stack = try await BeeVerse.createFull(dataDirectory: tempDir)

        // Now exists
        XCTAssertTrue(BeeVerse.exists(at: tempDir))

        try await stack.close()
    }

    func testBeeVerseWipe() async throws {
        // Create stack
        let stack = try await BeeVerse.createFull(dataDirectory: tempDir)
        try await stack.close()

        XCTAssertTrue(BeeVerse.exists(at: tempDir))

        // Wipe
        try BeeVerse.wipe(at: tempDir)

        XCTAssertFalse(BeeVerse.exists(at: tempDir))
    }

    func testKernelMountPaths() async throws {
        let stack = try await BeeVerse.createFull(dataDirectory: tempDir)

        // List mounts
        let mounts = await stack.kernel.mountPoints
        XCTAssertTrue(mounts.contains("/identity"))
        XCTAssertTrue(mounts.contains("/vault"))
        XCTAssertTrue(mounts.contains("/wallet"))
        XCTAssertTrue(mounts.contains("/nostr"))
        XCTAssertTrue(mounts.contains("/memory"))

        try await stack.close()
    }

    func testSecurityStackCreation() async throws {
        let (kernel, master, mnemonic) = try await createSecurityStack(
            dataDirectory: tempDir
        )

        XCTAssertFalse(mnemonic.isEmpty)
        XCTAssertTrue(master.npub.hasPrefix("npub1"))

        let mobi = try await kernel.read("/identity/mobi")
        XCTAssertNotNil(mobi)
        XCTAssertEqual(mobi?.data["full"]?.stringValue?.count, 21)

        master.zeroize()
        try await kernel.close()
    }
}
