// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

import XCTest
@testable import BeeVerseSecurity

final class MasterKeyTests: XCTestCase {

    // Standard test mnemonic (DO NOT USE IN PRODUCTION)
    let testMnemonic = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"

    func testMasterKeyFromMnemonic() throws {
        let master = try MasterKey(mnemonic: testMnemonic)

        XCTAssertEqual(master.mnemonic, testMnemonic)
        XCTAssertEqual(master.network, .mainnet)
    }

    func testMasterKeyGeneration() throws {
        let master = try MasterKey.generate()

        // Should have 24 words (256-bit strength)
        let words = master.mnemonic.split(separator: " ")
        XCTAssertEqual(words.count, 24)
    }

    func testMasterKey12Words() throws {
        let master = try MasterKey.generate(strength: 128)

        let words = master.mnemonic.split(separator: " ")
        XCTAssertEqual(words.count, 12)
    }

    func testNostrKeyDerivation() throws {
        let master = try MasterKey(mnemonic: testMnemonic)

        // Keys should be derived
        XCTAssertEqual(master.nostrPrivateKey.count, 32)
        XCTAssertEqual(master.nostrPublicKey.count, 32)

        // Bech32 encoding
        XCTAssertTrue(master.npub.hasPrefix("npub1"))
        XCTAssertTrue(master.nsec.hasPrefix("nsec1"))

        // Hex should be 64 chars (32 bytes)
        XCTAssertEqual(master.nostrPrivateKeyHex.count, 64)
        XCTAssertEqual(master.nostrPublicKeyHex.count, 64)
    }

    func testDeterministicDerivation() throws {
        let master1 = try MasterKey(mnemonic: testMnemonic)
        let master2 = try MasterKey(mnemonic: testMnemonic)

        // Same mnemonic should produce same keys
        XCTAssertEqual(master1.nostrPublicKeyHex, master2.nostrPublicKeyHex)
        XCTAssertEqual(master1.npub, master2.npub)
        XCTAssertEqual(master1.bitcoinXpub, master2.bitcoinXpub)
        XCTAssertEqual(master1.mobi.full, master2.mobi.full)
    }

    func testBitcoinKeyDerivation() throws {
        let master = try MasterKey(mnemonic: testMnemonic)

        // Should have xpub
        XCTAssertTrue(master.bitcoinXpub.hasPrefix("xpub") || master.bitcoinXpub.hasPrefix("tpub"))

        // Derive receive keys
        let receive0 = master.deriveReceiveKey(at: 0)
        let receive1 = master.deriveReceiveKey(at: 1)

        XCTAssertNotNil(receive0)
        XCTAssertNotNil(receive1)
        XCTAssertNotEqual(receive0, receive1)
    }

    func testWireGuardKeys() throws {
        let master = try MasterKey(mnemonic: testMnemonic)

        // Keys should be 32 bytes
        XCTAssertEqual(master.wireGuardPrivateKey.count, 32)
        XCTAssertEqual(master.wireGuardPublicKey.count, 32)

        // Base64 should work
        XCTAssertFalse(master.wireGuardPrivateKeyBase64.isEmpty)
        XCTAssertFalse(master.wireGuardPublicKeyBase64.isEmpty)
    }

    func testMobiDerivation() throws {
        let master = try MasterKey(mnemonic: testMnemonic)

        // Mobi should be 21 digits
        XCTAssertEqual(master.mobi.full.count, 21)

        // Display format should have hyphens
        let display = master.mobi.displayFormat
        XCTAssertTrue(display.contains("-"))
        XCTAssertEqual(display.filter { $0 == "-" }.count, 3) // XXX-XXX-XXX-XXX
    }

    func testConfigKeyDerivation() throws {
        let master = try MasterKey(mnemonic: testMnemonic)

        let config0 = master.deriveConfigKey(at: 0)
        let config1 = master.deriveConfigKey(at: 1)

        XCTAssertEqual(config0.count, 32)
        XCTAssertEqual(config1.count, 32)
        XCTAssertNotEqual(config0, config1)
    }

    func testInvalidMnemonic() {
        XCTAssertThrowsError(try MasterKey(mnemonic: "invalid mnemonic words")) { error in
            XCTAssertTrue(error is MasterKeyError)
        }

        XCTAssertThrowsError(try MasterKey(mnemonic: "one two three")) { error in
            XCTAssertTrue(error is MasterKeyError)
        }
    }

    func testZeroize() throws {
        var master: MasterKey? = try MasterKey(mnemonic: testMnemonic)
        let originalNpub = master?.npub

        master?.zeroize()

        // Mnemonic should be cleared (spaces)
        XCTAssertNotEqual(master?.mnemonic, testMnemonic)

        // Object can be deallocated
        master = nil

        // Create new instance to verify original data still works
        let newMaster = try MasterKey(mnemonic: testMnemonic)
        XCTAssertEqual(newMaster.npub, originalNpub)
    }

    func testNetworkSelection() throws {
        let mainnet = try MasterKey(mnemonic: testMnemonic, network: .mainnet)
        let testnet = try MasterKey(mnemonic: testMnemonic, network: .testnet)

        XCTAssertEqual(mainnet.network, .mainnet)
        XCTAssertEqual(testnet.network, .testnet)

        // Different networks should produce different xpubs
        XCTAssertNotEqual(mainnet.bitcoinXpub, testnet.bitcoinXpub)

        // But same Nostr keys (network-independent)
        XCTAssertEqual(mainnet.npub, testnet.npub)
    }

    func testSchnorrSigning() throws {
        let master = try MasterKey(mnemonic: testMnemonic)

        // Create a 32-byte hash to sign
        let messageHash = Data(repeating: 0x42, count: 32)
        let signature = try master.signSchnorr(messageHash)

        // Schnorr signatures are 64 bytes
        XCTAssertEqual(signature.count, 64)
    }
}
