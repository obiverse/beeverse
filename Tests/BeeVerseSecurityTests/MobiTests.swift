// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

import XCTest
@testable import BeeVerseSecurity

final class MobiTests: XCTestCase {

    func testMobiFromPublicKey() {
        // Create a test public key (32 bytes)
        let pubKey = Data(repeating: 0x42, count: 32)
        let mobi = Mobi(publicKey: pubKey)

        // Should have 21 digits
        XCTAssertEqual(mobi.full.count, 21)

        // All characters should be digits
        XCTAssertTrue(mobi.full.allSatisfy { $0.isNumber })
    }

    func testMobiDisplayFormat() {
        let pubKey = Data(repeating: 0x42, count: 32)
        let mobi = Mobi(publicKey: pubKey)

        let display = mobi.displayFormat

        // Should be XXX-XXX-XXX-XXX (15 chars including hyphens)
        XCTAssertEqual(display.count, 15)
        XCTAssertEqual(display.filter { $0 == "-" }.count, 3)

        // Extract digits
        let digits = display.replacingOccurrences(of: "-", with: "")
        XCTAssertEqual(digits.count, 12)
    }

    func testMobiFormats() {
        let pubKey = Data(repeating: 0x42, count: 32)
        let mobi = Mobi(publicKey: pubKey)

        // Display: 12 digits
        XCTAssertEqual(mobi.displayFormat.replacingOccurrences(of: "-", with: "").count, 12)

        // Extended: 15 digits
        XCTAssertEqual(mobi.extendedFormat.replacingOccurrences(of: "-", with: "").count, 15)

        // Long: 18 digits
        XCTAssertEqual(mobi.longFormat.replacingOccurrences(of: "-", with: "").count, 18)

        // Full: 21 digits
        XCTAssertEqual(mobi.fullFormat.replacingOccurrences(of: "-", with: "").count, 21)
    }

    func testMobiDeterministic() {
        let pubKey = Data(repeating: 0x42, count: 32)

        let mobi1 = Mobi(publicKey: pubKey)
        let mobi2 = Mobi(publicKey: pubKey)

        // Same pubkey should produce same Mobi
        XCTAssertEqual(mobi1.full, mobi2.full)
        XCTAssertEqual(mobi1.displayFormat, mobi2.displayFormat)
    }

    func testMobiUniqueness() {
        let pubKey1 = Data(repeating: 0x42, count: 32)
        let pubKey2 = Data(repeating: 0x43, count: 32)

        let mobi1 = Mobi(publicKey: pubKey1)
        let mobi2 = Mobi(publicKey: pubKey2)

        // Different pubkeys should produce different Mobis
        XCTAssertNotEqual(mobi1.full, mobi2.full)
    }

    func testMobiFromHex() {
        let hexPubKey = String(repeating: "42", count: 32) // 64 hex chars = 32 bytes
        let mobi = Mobi(publicKeyHex: hexPubKey)

        XCTAssertNotNil(mobi)
        XCTAssertEqual(mobi?.full.count, 21)
    }

    func testMobiFromInvalidHex() {
        // Too short
        let short = Mobi(publicKeyHex: "4242")
        XCTAssertNil(short)

        // Invalid hex
        let invalid = Mobi(publicKeyHex: "not-hex")
        XCTAssertNil(invalid)
    }

    func testMobiParsing() {
        let pubKey = Data(repeating: 0x42, count: 32)
        let mobi = Mobi(publicKey: pubKey)

        // Parse display format
        let parsed = Mobi.parse(mobi.displayFormat)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.count, 12)

        // Parse full format
        let parsedFull = Mobi.parse(mobi.full)
        XCTAssertNotNil(parsedFull)
        XCTAssertEqual(parsedFull?.count, 21)

        // Parse with spaces
        let withSpaces = Mobi.parse("650 073 047 435")
        XCTAssertNotNil(withSpaces)
    }

    func testMobiMatching() {
        let pubKey = Data(repeating: 0x42, count: 32)
        let mobi = Mobi(publicKey: pubKey)

        // Should match its own display format
        XCTAssertTrue(mobi.matches(partial: mobi.displayFormat))

        // Should match its own full format
        XCTAssertTrue(mobi.matches(partial: mobi.full))

        // Should not match a different number
        XCTAssertFalse(mobi.matches(partial: "000-000-000-000"))
    }

    func testMobiCodable() throws {
        let pubKey = Data(repeating: 0x42, count: 32)
        let original = Mobi(publicKey: pubKey)

        let encoder = JSONEncoder()
        let data = try encoder.encode(original)

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(Mobi.self, from: data)

        XCTAssertEqual(decoded.full, original.full)
        XCTAssertEqual(decoded.publicKey, original.publicKey)
    }

    func testMobiDescription() {
        let pubKey = Data(repeating: 0x42, count: 32)
        let mobi = Mobi(publicKey: pubKey)

        // String description should be display format
        let description = String(describing: mobi)
        XCTAssertEqual(description, mobi.displayFormat)
    }
}
