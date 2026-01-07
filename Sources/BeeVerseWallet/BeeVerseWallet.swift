// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # BeeVerse Wallet - Layer 2
///
/// Abstract wallet protocols for Bitcoin/Lightning integration.
/// Designed to support multiple SDK backends:
///
/// - **Breez SDK**: Lightning + Liquid
/// - **LDK Node**: Lightweight Lightning
/// - **BDK**: On-chain Bitcoin
///
/// ## Philosophy
///
/// The wallet layer defines WHAT a wallet does, not HOW.
/// SDK implementations provide the HOW.
///
/// ## Protocols
///
/// - `WalletProvider`: Core wallet operations
/// - `LightningProvider`: Lightning-specific operations
/// - `OnchainProvider`: On-chain Bitcoin operations
///
/// ## Usage
///
/// ```swift
/// // The wallet namespace wraps any provider
/// let provider = BreezProvider(config: ...)
/// let wallet = WalletNamespace(provider: provider)
///
/// kernel.mount("/wallet", wallet)
///
/// // Use via paths
/// let balance = try await kernel.read("/wallet/balance")
/// _ = try await kernel.write("/wallet/send", data: ["address": "bc1...", "amount": 10000])
/// ```

@_exported import NineSCore
@_exported import BeeVerseSecurity

/// BeeVerse Wallet version.
public let beeVerseWalletVersion = "0.1.0"

// MARK: - WalletBalance

/// Wallet balance information.
public struct WalletBalance: Sendable, Codable {
    /// Confirmed on-chain balance in satoshis.
    public let confirmed: UInt64

    /// Pending (unconfirmed) balance in satoshis.
    public let pending: UInt64

    /// Lightning channel balance in satoshis.
    public let lightning: UInt64

    /// Total balance (confirmed + lightning).
    public var total: UInt64 { confirmed + lightning }

    public init(confirmed: UInt64 = 0, pending: UInt64 = 0, lightning: UInt64 = 0) {
        self.confirmed = confirmed
        self.pending = pending
        self.lightning = lightning
    }
}

// MARK: - WalletProvider Protocol

/// Core wallet operations.
///
/// Implement this protocol to integrate a Bitcoin/Lightning SDK.
public protocol WalletProvider: Sendable {
    /// Connect to the wallet backend.
    func connect() async throws

    /// Disconnect from the wallet backend.
    func disconnect() async throws

    /// Get current balance.
    func getBalance() async throws -> WalletBalance

    /// Get a new receive address.
    func getReceiveAddress() async throws -> String

    /// Send to an address or invoice.
    func send(destination: String, amount: UInt64?, memo: String?) async throws -> String

    /// Sync with the blockchain.
    func sync() async throws
}

// MARK: - LightningProvider Protocol

/// Lightning-specific operations.
public protocol LightningProvider: WalletProvider {
    /// Create a Lightning invoice.
    func createInvoice(amount: UInt64, memo: String?) async throws -> String

    /// Pay a Lightning invoice.
    func payInvoice(_ bolt11: String) async throws -> String

    /// Get inbound/outbound liquidity.
    func getLiquidity() async throws -> (inbound: UInt64, outbound: UInt64)
}

// MARK: - WalletNamespace

/// Wallet as a Nine S namespace.
///
/// Wraps any WalletProvider to expose wallet operations via paths.
public actor WalletNamespace: Namespace {
    private let provider: any WalletProvider
    private var isClosed = false
    private var watchers: [String: [AsyncStream<Scroll>.Continuation]] = [:]

    public init(provider: any WalletProvider) {
        self.provider = provider
    }

    public func read(_ path: String) async throws -> Scroll? {
        guard !isClosed else { throw NineError.closed }

        let normalized = NinePath.normalize(path)

        switch normalized {
        case "/status":
            return Scroll(key: normalized, ["connected": true], meta: Meta(schema: "wallet/status@v1"))

        case "/balance":
            let balance = try await provider.getBalance()
            return Scroll(
                key: normalized,
                [
                    "confirmed": .int(Int64(balance.confirmed)),
                    "pending": .int(Int64(balance.pending)),
                    "lightning": .int(Int64(balance.lightning)),
                    "total": .int(Int64(balance.total))
                ],
                meta: Meta(schema: "wallet/balance@v1")
            )

        case "/address":
            let address = try await provider.getReceiveAddress()
            return Scroll(key: normalized, ["address": .string(address)], meta: Meta(schema: "wallet/address@v1"))

        default:
            return nil
        }
    }

    public func write(_ path: String, data: ScrollData, meta: Meta?) async throws -> Scroll {
        guard !isClosed else { throw NineError.closed }

        let normalized = NinePath.normalize(path)

        switch normalized {
        case "/send":
            guard let dest = data["destination"]?.stringValue else {
                throw NineError.invalidData("Missing destination")
            }
            let amount = data["amount"]?.intValue.map { UInt64($0) }
            let memo = data["memo"]?.stringValue

            let txid = try await provider.send(destination: dest, amount: amount, memo: memo)
            return Scroll(key: normalized, ["txid": .string(txid)], meta: Meta(schema: "wallet/send@v1"))

        case "/sync":
            try await provider.sync()
            return Scroll(key: normalized, ["synced": true], meta: Meta(schema: "wallet/sync@v1"))

        default:
            throw NineError.notFound("Unknown write path: \(path)")
        }
    }

    public func list(_ prefix: String) async throws -> [String] {
        ["/status", "/balance", "/address", "/send", "/sync"]
    }

    public func watch(_ pattern: String) -> AsyncStream<Scroll> {
        AsyncStream { _ in }
    }

    public func close() async throws {
        isClosed = true
        try await provider.disconnect()
    }
}

// MARK: - MockWalletProvider

/// Mock wallet provider for testing.
public actor MockWalletProvider: WalletProvider {
    public var balance: WalletBalance
    public var address: String

    public init(balance: WalletBalance = WalletBalance(), address: String = "bc1qmock...") {
        self.balance = balance
        self.address = address
    }

    public func connect() async throws {}
    public func disconnect() async throws {}

    public func getBalance() async throws -> WalletBalance {
        balance
    }

    public func getReceiveAddress() async throws -> String {
        address
    }

    public func send(destination: String, amount: UInt64?, memo: String?) async throws -> String {
        "mock_txid_\(UUID().uuidString.prefix(8))"
    }

    public func sync() async throws {}
}
