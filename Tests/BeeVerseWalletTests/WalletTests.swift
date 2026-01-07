// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

import XCTest
@testable import BeeVerseWallet
@testable import NineSCore

final class WalletTests: XCTestCase {

    func testMockWalletProvider() async throws {
        let provider = MockWalletProvider(
            balance: WalletBalance(confirmed: 100000, pending: 5000, lightning: 50000),
            address: "bc1qtest..."
        )

        try await provider.connect()

        let balance = try await provider.getBalance()
        XCTAssertEqual(balance.confirmed, 100000)
        XCTAssertEqual(balance.pending, 5000)
        XCTAssertEqual(balance.lightning, 50000)
        XCTAssertEqual(balance.total, 150000)

        let address = try await provider.getReceiveAddress()
        XCTAssertEqual(address, "bc1qtest...")

        try await provider.disconnect()
    }

    func testWalletNamespaceRead() async throws {
        let provider = MockWalletProvider(
            balance: WalletBalance(confirmed: 100000),
            address: "bc1qtest..."
        )
        let wallet = WalletNamespace(provider: provider)

        // Read balance
        let balance = try await wallet.read("/balance")
        XCTAssertNotNil(balance)
        XCTAssertEqual(balance?.data["confirmed"]?.intValue, 100000)

        // Read address
        let address = try await wallet.read("/address")
        XCTAssertNotNil(address)
        XCTAssertEqual(address?.data["address"]?.stringValue, "bc1qtest...")

        // Read status
        let status = try await wallet.read("/status")
        XCTAssertNotNil(status)
        XCTAssertEqual(status?.data["connected"]?.boolValue, true)
    }

    func testWalletNamespaceWrite() async throws {
        let provider = MockWalletProvider()
        let wallet = WalletNamespace(provider: provider)

        // Send
        let send = try await wallet.write("/send", data: [
            "destination": .string("bc1qrecipient..."),
            "amount": .int(10000),
            "memo": .string("Test payment")
        ], meta: nil)

        XCTAssertNotNil(send.data["txid"]?.stringValue)

        // Sync
        let sync = try await wallet.write("/sync", data: .null, meta: nil)
        XCTAssertEqual(sync.data["synced"]?.boolValue, true)
    }

    func testWalletNamespaceList() async throws {
        let provider = MockWalletProvider()
        let wallet = WalletNamespace(provider: provider)

        let paths = try await wallet.list("/")
        XCTAssertTrue(paths.contains("/balance"))
        XCTAssertTrue(paths.contains("/address"))
        XCTAssertTrue(paths.contains("/send"))
    }

    func testWalletBalance() {
        let balance = WalletBalance(confirmed: 100, pending: 50, lightning: 200)

        XCTAssertEqual(balance.confirmed, 100)
        XCTAssertEqual(balance.pending, 50)
        XCTAssertEqual(balance.lightning, 200)
        XCTAssertEqual(balance.total, 300) // confirmed + lightning
    }
}
