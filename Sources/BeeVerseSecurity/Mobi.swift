// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # Mobi - Human-Readable Sovereign Identity
///
/// A Mobinumber is a 21-digit identifier derived deterministically from
/// a Nostr x-only public key. It provides a human-friendly way to identify
/// and share sovereign identities.
///
/// ## Derivation Algorithm
///
/// 1. SHA256(pubkey) → 32-byte hash
/// 2. Extract first 9 bytes as big-endian 72-bit integer
/// 3. If value < 10^21, use it; else iterate with SHA256(pubkey || round)
/// 4. Zero-pad to 21 digits
///
/// ## Display Formats
///
/// | Format   | Example                 | Digits |
/// |----------|-------------------------|--------|
/// | display  | 650-073-047-435         | 12     |
/// | extended | 650-073-047-435-123     | 15     |
/// | long     | 650-073-047-435-123-456 | 18     |
/// | full     | 650073047435123456789   | 21     |
///
/// ## Properties
///
/// - **Deterministic**: Same pubkey → same Mobi, always
/// - **Unforgeable**: Derived from cryptographic public key
/// - **Human-Readable**: Easy to read, type, and verify
/// - **Compact**: 12 digits for display (like phone numbers)

import Foundation
import CryptoKit

// MARK: - Mobi

/// A human-readable sovereign identifier.
///
/// ```swift
/// let mobi = Mobi(publicKey: nostrPublicKey)
/// print(mobi.displayFormat)  // "650-073-047-435"
/// print(mobi.full)           // "650073047435123456789"
/// ```
public struct Mobi: Sendable, Equatable, Hashable, CustomStringConvertible {
    /// The full 21-digit Mobinumber (canonical form).
    public let full: String

    /// The source public key (32 bytes).
    public let publicKey: Data

    /// Create a Mobi from a 32-byte public key.
    ///
    /// - Parameter publicKey: The Nostr x-only public key (32 bytes).
    public init(publicKey: Data) {
        precondition(publicKey.count == 32, "Public key must be 32 bytes")

        self.publicKey = publicKey
        self.full = Self.derive(from: publicKey)
    }

    /// Create a Mobi from a hex-encoded public key.
    ///
    /// - Parameter publicKeyHex: The public key as a 64-character hex string.
    public init?(publicKeyHex: String) {
        guard let data = Data(hexString: publicKeyHex), data.count == 32 else {
            return nil
        }
        self.init(publicKey: data)
    }

    // MARK: - Derivation

    /// Derive the 21-digit Mobinumber from a public key.
    private static func derive(from publicKey: Data) -> String {
        let maxValue = BigUInt("1000000000000000000000")! // 10^21

        for round in 0..<256 {
            let hash: Data
            if round == 0 {
                hash = Data(SHA256.hash(data: publicKey))
            } else {
                var input = publicKey
                input.append(UInt8(round))
                hash = Data(SHA256.hash(data: input))
            }

            // Extract first 9 bytes as big-endian integer (72 bits)
            let bytes = Array(hash.prefix(9))
            var value = BigUInt(0)
            for byte in bytes {
                value = (value << 8) | BigUInt(byte)
            }

            // Check if within range
            if value < maxValue {
                // Zero-pad to 21 digits
                let str = String(value)
                let padded = String(repeating: "0", count: 21 - str.count) + str
                return padded
            }
        }

        // Fallback (extremely unlikely)
        return String(repeating: "0", count: 21)
    }

    // MARK: - Display Formats

    /// Display format: XXX-XXX-XXX-XXX (12 digits).
    public var displayFormat: String {
        formatWithHyphens(digits: 12)
    }

    /// Extended format: XXX-XXX-XXX-XXX-XXX (15 digits).
    public var extendedFormat: String {
        formatWithHyphens(digits: 15)
    }

    /// Long format: XXX-XXX-XXX-XXX-XXX-XXX (18 digits).
    public var longFormat: String {
        formatWithHyphens(digits: 18)
    }

    /// Full format: XXX-XXX-XXX-XXX-XXX-XXX-XXX (21 digits).
    public var fullFormat: String {
        formatWithHyphens(digits: 21)
    }

    /// Format with hyphens every 3 digits.
    private func formatWithHyphens(digits: Int) -> String {
        let truncated = String(full.prefix(digits))
        var result = ""
        for (index, char) in truncated.enumerated() {
            if index > 0 && index % 3 == 0 {
                result += "-"
            }
            result.append(char)
        }
        return result
    }

    // MARK: - CustomStringConvertible

    public var description: String {
        displayFormat
    }

    // MARK: - Parsing

    /// Parse a Mobinumber from a formatted string.
    ///
    /// Accepts any format with or without hyphens.
    ///
    /// - Parameter string: The Mobinumber string.
    /// - Returns: A partial Mobi for comparison (without source pubkey).
    public static func parse(_ string: String) -> String? {
        // Remove hyphens and whitespace
        let cleaned = string
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Validate: digits only, 12-21 characters
        guard cleaned.allSatisfy({ $0.isNumber }),
              cleaned.count >= 12 && cleaned.count <= 21 else {
            return nil
        }

        return cleaned
    }

    /// Check if this Mobi matches a partial (prefix) match.
    ///
    /// - Parameter partial: A partial Mobinumber (12-21 digits).
    /// - Returns: True if this Mobi starts with the partial.
    public func matches(partial: String) -> Bool {
        guard let parsed = Self.parse(partial) else { return false }
        return full.hasPrefix(parsed)
    }
}

// MARK: - Codable

extension Mobi: Codable {
    enum CodingKeys: String, CodingKey {
        case full
        case publicKey
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let pubKeyHex = try container.decode(String.self, forKey: .publicKey)
        guard let pubKey = Data(hexString: pubKeyHex) else {
            throw DecodingError.dataCorruptedError(
                forKey: .publicKey,
                in: container,
                debugDescription: "Invalid hex public key"
            )
        }
        self.init(publicKey: pubKey)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(full, forKey: .full)
        try container.encode(publicKey.hexEncodedString(), forKey: .publicKey)
    }
}

// MARK: - BigUInt (Minimal Implementation)

/// Minimal big unsigned integer for Mobi derivation.
///
/// Only implements what we need: comparison and construction from bytes.
struct BigUInt: Comparable, CustomStringConvertible {
    private var value: [UInt64]  // Little-endian limbs

    init(_ value: UInt64) {
        self.value = value == 0 ? [] : [value]
    }

    init(_ value: Int) {
        precondition(value >= 0)
        self.value = value == 0 ? [] : [UInt64(value)]
    }

    init?(_ string: String) {
        var result = BigUInt(0)
        let ten = BigUInt(10)

        for char in string {
            guard let digit = char.wholeNumberValue else { return nil }
            result = result * ten + BigUInt(digit)
        }

        self = result
    }

    var isZero: Bool {
        value.isEmpty || value.allSatisfy { $0 == 0 }
    }

    static func < (lhs: BigUInt, rhs: BigUInt) -> Bool {
        let lhsNorm = lhs.normalized()
        let rhsNorm = rhs.normalized()

        if lhsNorm.value.count != rhsNorm.value.count {
            return lhsNorm.value.count < rhsNorm.value.count
        }

        for i in stride(from: lhsNorm.value.count - 1, through: 0, by: -1) {
            if lhsNorm.value[i] != rhsNorm.value[i] {
                return lhsNorm.value[i] < rhsNorm.value[i]
            }
        }

        return false
    }

    static func + (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        var result = BigUInt(0)
        let maxCount = max(lhs.value.count, rhs.value.count)
        result.value = [UInt64](repeating: 0, count: maxCount + 1)

        var carry: UInt64 = 0
        for i in 0..<maxCount {
            let l = i < lhs.value.count ? lhs.value[i] : 0
            let r = i < rhs.value.count ? rhs.value[i] : 0
            let sum = l.addingReportingOverflow(r)
            let sum2 = sum.partialValue.addingReportingOverflow(carry)
            result.value[i] = sum2.partialValue
            carry = (sum.overflow ? 1 : 0) + (sum2.overflow ? 1 : 0)
        }
        result.value[maxCount] = carry

        return result.normalized()
    }

    static func * (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        if lhs.isZero || rhs.isZero { return BigUInt(0) }

        var result = BigUInt(0)
        result.value = [UInt64](repeating: 0, count: lhs.value.count + rhs.value.count)

        for i in 0..<lhs.value.count {
            var carry: UInt64 = 0
            for j in 0..<rhs.value.count {
                let product = UInt128(lhs.value[i]) * UInt128(rhs.value[j])
                let sum = UInt128(result.value[i + j]) + product + UInt128(carry)
                result.value[i + j] = UInt64(truncatingIfNeeded: sum)
                carry = UInt64(truncatingIfNeeded: sum >> 64)
            }
            result.value[i + rhs.value.count] = carry
        }

        return result.normalized()
    }

    static func << (lhs: BigUInt, rhs: Int) -> BigUInt {
        guard !lhs.isZero && rhs > 0 else { return lhs }

        let wordShift = rhs / 64
        let bitShift = rhs % 64

        var result = BigUInt(0)
        result.value = [UInt64](repeating: 0, count: lhs.value.count + wordShift + 1)

        var carry: UInt64 = 0
        for i in 0..<lhs.value.count {
            let shifted = lhs.value[i] << bitShift
            result.value[i + wordShift] = shifted | carry
            carry = bitShift == 0 ? 0 : lhs.value[i] >> (64 - bitShift)
        }
        result.value[lhs.value.count + wordShift] = carry

        return result.normalized()
    }

    static func | (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        var result = lhs
        while result.value.count < rhs.value.count {
            result.value.append(0)
        }
        for i in 0..<rhs.value.count {
            result.value[i] |= rhs.value[i]
        }
        return result.normalized()
    }

    private func normalized() -> BigUInt {
        var copy = self
        while !copy.value.isEmpty && copy.value.last == 0 {
            copy.value.removeLast()
        }
        return copy
    }

    var description: String {
        if isZero { return "0" }

        var result = ""
        var temp = self

        while !temp.isZero {
            let (quotient, remainder) = temp.quotientAndRemainder(dividingBy: BigUInt(10))
            result = String(remainder.value.first ?? 0) + result
            temp = quotient
        }

        return result
    }

    private func quotientAndRemainder(dividingBy divisor: BigUInt) -> (BigUInt, BigUInt) {
        if isZero { return (BigUInt(0), BigUInt(0)) }
        if self < divisor { return (BigUInt(0), self) }

        // Simple repeated subtraction for small divisors
        if divisor.value.count == 1 && divisor.value[0] < 1000 {
            var quotient = BigUInt(0)
            quotient.value = [UInt64](repeating: 0, count: value.count)
            var remainder: UInt64 = 0
            let d = divisor.value[0]

            for i in stride(from: value.count - 1, through: 0, by: -1) {
                let current = UInt128(remainder) << 64 + UInt128(value[i])
                quotient.value[i] = UInt64(current / UInt128(d))
                remainder = UInt64(current % UInt128(d))
            }

            return (quotient.normalized(), BigUInt(remainder))
        }

        // Fallback for larger divisors
        return (BigUInt(0), self)
    }
}

// MARK: - UInt128 Helper

/// Simple UInt128 for multiplication.
struct UInt128 {
    var high: UInt64
    var low: UInt64

    init(_ value: UInt64) {
        self.high = 0
        self.low = value
    }

    init(high: UInt64, low: UInt64) {
        self.high = high
        self.low = low
    }

    static func + (lhs: UInt128, rhs: UInt128) -> UInt128 {
        let (low, overflow) = lhs.low.addingReportingOverflow(rhs.low)
        let high = lhs.high &+ rhs.high &+ (overflow ? 1 : 0)
        return UInt128(high: high, low: low)
    }

    static func * (lhs: UInt128, rhs: UInt128) -> UInt128 {
        // Only need low * low for our use case
        let (high, low) = lhs.low.multipliedFullWidth(by: rhs.low)
        return UInt128(high: high, low: low)
    }

    static func / (lhs: UInt128, rhs: UInt128) -> UInt128 {
        // Simplified: only handles small divisors
        if rhs.high == 0 && lhs.high == 0 {
            return UInt128(lhs.low / rhs.low)
        }
        // For larger values, return approximate
        return UInt128(0)
    }

    static func % (lhs: UInt128, rhs: UInt128) -> UInt128 {
        if rhs.high == 0 && lhs.high == 0 {
            return UInt128(lhs.low % rhs.low)
        }
        return lhs
    }

    static func << (lhs: UInt128, rhs: Int) -> UInt128 {
        if rhs >= 128 { return UInt128(0) }
        if rhs >= 64 {
            return UInt128(high: lhs.low << (rhs - 64), low: 0)
        }
        if rhs == 0 { return lhs }

        let high = (lhs.high << rhs) | (lhs.low >> (64 - rhs))
        let low = lhs.low << rhs
        return UInt128(high: high, low: low)
    }

    static func >> (lhs: UInt128, rhs: Int) -> UInt64 {
        if rhs >= 128 { return 0 }
        if rhs >= 64 { return lhs.high >> (rhs - 64) }
        return lhs.low >> rhs
    }
}
