// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # Scroll - The Atom of Meaning
///
/// Everything in Nine S is a Scroll. A Scroll is a self-describing envelope
/// that carries data through the system. The kernel routes by path; domains
/// interpret by schema.
///
/// > "Data carries its own meaning. Operations are frozen at five."
///
/// ## Design Philosophy
///
/// From SICP: Use ≠ Representation. The Scroll separates:
/// - **Key**: WHERE the data lives (routing)
/// - **Data**: WHAT the data is (opaque to kernel)
/// - **Meta**: HOW to interpret it (schema, version, provenance)
///
/// The kernel NEVER interprets data or schema. It only routes paths.
/// Domain applications interpret meaning.

import Foundation

// MARK: - Scroll

/// The universal data envelope in Nine S.
///
/// A Scroll is immutable once created. To update, write a new Scroll at the same path.
///
/// ```swift
/// let balance = Scroll(
///     key: "/wallet/balance",
///     data: .object(["confirmed": .int(100000), "pending": .int(5000)]),
///     meta: Meta(schema: "beeverse/balance@v1")
/// )
/// ```
public struct Scroll: Sendable, Equatable, Hashable {
    /// The path that identifies this Scroll.
    /// Paths are hierarchical, Unix-style: `/wallet/balance`, `/identity/npub`
    public let key: String

    /// The payload data. Opaque to the kernel.
    public let data: ScrollData

    /// Optional metadata for interpretation and provenance.
    public let meta: Meta?

    /// Create a new Scroll.
    public init(key: String, data: ScrollData, meta: Meta? = nil) {
        self.key = key
        self.data = data
        self.meta = meta
    }

    /// Create a Scroll with dictionary data.
    public init(key: String, _ dictionary: [String: ScrollData], meta: Meta? = nil) {
        self.key = key
        self.data = .object(dictionary)
        self.meta = meta
    }

    /// Create a Scroll from any Codable value.
    public init<T: Encodable>(key: String, value: T, meta: Meta? = nil) throws {
        self.key = key
        self.data = try ScrollData(encoding: value)
        self.meta = meta
    }
}

// MARK: - Meta

/// Metadata envelope for a Scroll.
///
/// Contains schema hints, versioning, provenance, and optional cryptographic signatures.
public struct Meta: Sendable, Equatable, Hashable {
    // MARK: Frozen Core

    /// Schema identifier (e.g., "beeverse/balance@v1", "nostr/event@nip01")
    public let schema: String?

    /// Version number, incremented on each write to this path.
    public let version: UInt64

    /// SHA-256 hash of [key + JSON(data)], computed by implementation.
    public let hash: String?

    /// Unix timestamp in milliseconds.
    public let time: UInt64

    // MARK: Postal Routing

    /// Sender address (Mobinumber or agent ID).
    public let from: String?

    /// Destination address for routing.
    public let to: String?

    // MARK: Security

    /// Ed25519 or Schnorr signature over [key + data + time].
    public let signature: String?

    /// Create metadata.
    public init(
        schema: String? = nil,
        version: UInt64 = 1,
        hash: String? = nil,
        time: UInt64? = nil,
        from: String? = nil,
        to: String? = nil,
        signature: String? = nil
    ) {
        self.schema = schema
        self.version = version
        self.hash = hash
        self.time = time ?? UInt64(Date().timeIntervalSince1970 * 1000)
        self.from = from
        self.to = to
        self.signature = signature
    }

    /// Create a new Meta with incremented version.
    public func incrementVersion() -> Meta {
        Meta(
            schema: schema,
            version: version + 1,
            hash: hash,
            time: UInt64(Date().timeIntervalSince1970 * 1000),
            from: from,
            to: to,
            signature: nil  // Signature invalidated on version change
        )
    }
}

// MARK: - ScrollData

/// JSON-like data type for Scroll payloads.
///
/// Supports null, bool, int, double, string, array, and object.
/// This is the lingua franca of Nine S - all data flows as ScrollData.
public enum ScrollData: Sendable, Equatable, Hashable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case data(Data)
    case array([ScrollData])
    case object([String: ScrollData])

    // MARK: Convenience Accessors

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    public var boolValue: Bool? {
        if case .bool(let v) = self { return v }
        return nil
    }

    public var intValue: Int64? {
        if case .int(let v) = self { return v }
        return nil
    }

    public var doubleValue: Double? {
        if case .double(let v) = self { return v }
        if case .int(let v) = self { return Double(v) }
        return nil
    }

    public var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }

    public var dataValue: Data? {
        if case .data(let v) = self { return v }
        return nil
    }

    public var arrayValue: [ScrollData]? {
        if case .array(let v) = self { return v }
        return nil
    }

    public var objectValue: [String: ScrollData]? {
        if case .object(let v) = self { return v }
        return nil
    }

    /// Subscript for object access.
    public subscript(key: String) -> ScrollData? {
        if case .object(let dict) = self {
            return dict[key]
        }
        return nil
    }

    /// Subscript for array access.
    public subscript(index: Int) -> ScrollData? {
        if case .array(let arr) = self, index >= 0 && index < arr.count {
            return arr[index]
        }
        return nil
    }
}

// MARK: - ScrollData Codable

extension ScrollData: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? container.decode(Int64.self) {
            self = .int(int)
        } else if let double = try? container.decode(Double.self) {
            self = .double(double)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([ScrollData].self) {
            self = .array(array)
        } else if let object = try? container.decode([String: ScrollData].self) {
            self = .object(object)
        } else {
            throw DecodingError.typeMismatch(
                ScrollData.self,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Cannot decode ScrollData"
                )
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let v):
            try container.encode(v)
        case .int(let v):
            try container.encode(v)
        case .double(let v):
            try container.encode(v)
        case .string(let v):
            try container.encode(v)
        case .data(let v):
            try container.encode(v.base64EncodedString())
        case .array(let v):
            try container.encode(v)
        case .object(let v):
            try container.encode(v)
        }
    }

    /// Create ScrollData from any Encodable value.
    public init<T: Encodable>(encoding value: T) throws {
        let encoder = JSONEncoder()
        let data = try encoder.encode(value)
        let decoder = JSONDecoder()
        self = try decoder.decode(ScrollData.self, from: data)
    }

    /// Decode ScrollData to any Decodable type.
    public func decode<T: Decodable>(as type: T.Type) throws -> T {
        let encoder = JSONEncoder()
        let data = try encoder.encode(self)
        let decoder = JSONDecoder()
        return try decoder.decode(T.self, from: data)
    }
}

// MARK: - Scroll Codable

extension Scroll: Codable {
    enum CodingKeys: String, CodingKey {
        case key
        case data
        case meta
    }
}

extension Meta: Codable {
    enum CodingKeys: String, CodingKey {
        case schema
        case version
        case hash
        case time
        case from
        case to
        case signature
    }
}

// MARK: - ScrollData ExpressibleBy Literals

extension ScrollData: ExpressibleByNilLiteral {
    public init(nilLiteral: ()) {
        self = .null
    }
}

extension ScrollData: ExpressibleByBooleanLiteral {
    public init(booleanLiteral value: Bool) {
        self = .bool(value)
    }
}

extension ScrollData: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int64) {
        self = .int(value)
    }
}

extension ScrollData: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Double) {
        self = .double(value)
    }
}

extension ScrollData: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self = .string(value)
    }
}

extension ScrollData: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: ScrollData...) {
        self = .array(elements)
    }
}

extension ScrollData: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, ScrollData)...) {
        self = .object(Dictionary(uniqueKeysWithValues: elements))
    }
}

// MARK: - Scroll Helpers

extension Scroll {
    /// Check if this is an error scroll.
    public var isError: Bool {
        meta?.schema?.hasPrefix("error/") ?? false
    }

    /// Get error message if this is an error scroll.
    public var errorMessage: String? {
        guard isError else { return nil }
        return data["message"]?.stringValue
    }

    /// Create an error scroll.
    public static func error(
        _ message: String,
        code: String = "internal",
        path: String = "/error"
    ) -> Scroll {
        Scroll(
            key: path,
            data: .object([
                "message": .string(message),
                "code": .string(code)
            ]),
            meta: Meta(schema: "error/\(code)")
        )
    }
}
