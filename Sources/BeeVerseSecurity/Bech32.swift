// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # Bech32 - Human-Readable Encoding
///
/// Implementation of BIP-173 Bech32 encoding for Nostr keys (npub, nsec).
///
/// Bech32 provides:
/// - Case-insensitive encoding
/// - Error detection with checksum
/// - Human-readable prefix (hrp)

import Foundation

// MARK: - Bech32

/// Bech32 encoding/decoding utilities.
public enum Bech32 {
    /// The Bech32 character set.
    private static let charset = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l")

    /// Reverse lookup for decoding.
    private static let charsetReverse: [Character: UInt8] = {
        var map: [Character: UInt8] = [:]
        for (index, char) in charset.enumerated() {
            map[char] = UInt8(index)
        }
        return map
    }()

    // MARK: - Encoding

    /// Encode data as Bech32 with the given human-readable prefix.
    ///
    /// - Parameters:
    ///   - hrp: Human-readable prefix (e.g., "npub", "nsec").
    ///   - data: The data to encode (will be converted to 5-bit groups).
    /// - Returns: Bech32-encoded string.
    public static func encode(hrp: String, data: Data) -> String {
        // Convert 8-bit data to 5-bit groups
        let converted = convertBits(data: Array(data), fromBits: 8, toBits: 5, pad: true)

        // Compute checksum
        let checksum = createChecksum(hrp: hrp, data: converted)

        // Combine and encode
        let combined = converted + checksum
        let encoded = combined.map { charset[Int($0)] }

        return hrp + "1" + String(encoded)
    }

    /// Decode a Bech32 string.
    ///
    /// - Parameter string: The Bech32-encoded string.
    /// - Returns: Tuple of (hrp, data) or nil if invalid.
    public static func decode(_ string: String) -> (hrp: String, data: Data)? {
        let lowered = string.lowercased()

        // Find separator
        guard let separatorIndex = lowered.lastIndex(of: "1") else {
            return nil
        }

        let hrp = String(lowered[..<separatorIndex])
        let dataPartStart = lowered.index(after: separatorIndex)
        let dataPart = String(lowered[dataPartStart...])

        // Decode characters to 5-bit values
        var values: [UInt8] = []
        for char in dataPart {
            guard let value = charsetReverse[char] else {
                return nil
            }
            values.append(value)
        }

        // Verify checksum
        guard verifyChecksum(hrp: hrp, data: values) else {
            return nil
        }

        // Remove checksum (last 6 values)
        let dataValues = Array(values.dropLast(6))

        // Convert 5-bit groups to 8-bit data
        guard let converted = convertBits(data: dataValues, fromBits: 5, toBits: 8, pad: false) else {
            return nil
        }

        return (hrp, Data(converted))
    }

    // MARK: - Checksum

    private static func polymod(_ values: [UInt8]) -> UInt32 {
        let generator: [UInt32] = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3]
        var chk: UInt32 = 1

        for value in values {
            let top = chk >> 25
            chk = ((chk & 0x1ffffff) << 5) ^ UInt32(value)
            for i in 0..<5 {
                if (top >> i) & 1 == 1 {
                    chk ^= generator[i]
                }
            }
        }

        return chk
    }

    private static func hrpExpand(_ hrp: String) -> [UInt8] {
        var result: [UInt8] = []

        for char in hrp {
            result.append(UInt8(char.asciiValue! >> 5))
        }
        result.append(0)
        for char in hrp {
            result.append(UInt8(char.asciiValue! & 31))
        }

        return result
    }

    private static func createChecksum(hrp: String, data: [UInt8]) -> [UInt8] {
        let values = hrpExpand(hrp) + data + [0, 0, 0, 0, 0, 0]
        let polymodValue = polymod(values) ^ 1

        var checksum: [UInt8] = []
        for i in 0..<6 {
            checksum.append(UInt8((polymodValue >> (5 * (5 - i))) & 31))
        }

        return checksum
    }

    private static func verifyChecksum(hrp: String, data: [UInt8]) -> Bool {
        polymod(hrpExpand(hrp) + data) == 1
    }

    // MARK: - Bit Conversion

    private static func convertBits(data: [UInt8], fromBits: Int, toBits: Int, pad: Bool) -> [UInt8]? {
        var acc: UInt32 = 0
        var bits: Int = 0
        var result: [UInt8] = []
        let maxValue: UInt32 = (1 << toBits) - 1

        for value in data {
            if Int(value) >> fromBits != 0 {
                return nil
            }
            acc = (acc << fromBits) | UInt32(value)
            bits += fromBits
            while bits >= toBits {
                bits -= toBits
                result.append(UInt8((acc >> bits) & maxValue))
            }
        }

        if pad {
            if bits > 0 {
                result.append(UInt8((acc << (toBits - bits)) & maxValue))
            }
        } else if bits >= fromBits || (acc << (toBits - bits)) & maxValue != 0 {
            return nil
        }

        return result
    }
}

// MARK: - Convenience Extensions

extension Bech32 {
    /// Encode a Nostr public key (npub).
    public static func encodeNpub(_ publicKey: Data) -> String {
        encode(hrp: "npub", data: publicKey)
    }

    /// Encode a Nostr private key (nsec).
    public static func encodeNsec(_ privateKey: Data) -> String {
        encode(hrp: "nsec", data: privateKey)
    }

    /// Decode a Nostr public key (npub).
    public static func decodeNpub(_ string: String) -> Data? {
        guard let (hrp, data) = decode(string), hrp == "npub" else {
            return nil
        }
        return data
    }

    /// Decode a Nostr private key (nsec).
    public static func decodeNsec(_ string: String) -> Data? {
        guard let (hrp, data) = decode(string), hrp == "nsec" else {
            return nil
        }
        return data
    }
}
