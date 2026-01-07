// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # Namespace - The Five Frozen Operations
///
/// A Namespace is the interface to any data domain. Every backend implements
/// exactly five operations. There will never be a sixth.
///
/// > "New capabilities emerge from new Namespaces, never new operations."
///
/// ## The Categorical Imperative
///
/// Code as if your pattern were universal law. Every data source - memory,
/// disk, database, network, hardware wallet - implements this same interface.
///
/// ## Operations
///
/// 1. **read(path)** → Scroll? — Know what exists
/// 2. **write(path, data)** → Scroll — Create or update
/// 3. **list(prefix)** → [String] — Enumerate paths
/// 4. **watch(pattern)** → AsyncStream<Scroll> — Observe changes
/// 5. **close()** — Release resources

import Foundation

// MARK: - NineError

/// Errors in the Nine S system.
public enum NineError: Error, Sendable, Equatable {
    /// The namespace has been closed.
    case closed

    /// The path was not found.
    case notFound(String)

    /// The path is invalid.
    case invalidPath(String)

    /// The data is invalid.
    case invalidData(String)

    /// Permission denied.
    case permissionDenied(String)

    /// Internal error.
    case `internal`(String)

    /// Timeout waiting for operation.
    case timeout

    /// Network error.
    case network(String)
}

// MARK: - NineResult

/// Result type for Nine S operations.
public typealias NineResult<T> = Result<T, NineError>

// MARK: - Namespace Protocol

/// The fundamental interface for all data domains in Nine S.
///
/// Every namespace implements exactly five operations:
/// - `read`: Retrieve a scroll by path
/// - `write`: Store data at a path
/// - `list`: Enumerate paths under a prefix
/// - `watch`: Observe changes matching a pattern
/// - `close`: Release resources
///
/// ## Example Implementation
///
/// ```swift
/// actor MemoryNamespace: Namespace {
///     private var scrolls: [String: Scroll] = [:]
///
///     func read(_ path: String) async throws -> Scroll? {
///         scrolls[path]
///     }
///
///     func write(_ path: String, data: ScrollData, meta: Meta?) async throws -> Scroll {
///         let scroll = Scroll(key: path, data: data, meta: meta)
///         scrolls[path] = scroll
///         return scroll
///     }
///     // ... etc
/// }
/// ```
public protocol Namespace: Sendable {
    /// Read a scroll at the given path.
    ///
    /// - Parameter path: The path to read from.
    /// - Returns: The scroll if it exists, nil otherwise.
    /// - Throws: `NineError` on system failure.
    func read(_ path: String) async throws -> Scroll?

    /// Write data to the given path.
    ///
    /// - Parameters:
    ///   - path: The path to write to.
    ///   - data: The data to write.
    ///   - meta: Optional metadata (schema, etc).
    /// - Returns: The written scroll with computed hash and version.
    /// - Throws: `NineError` on failure.
    func write(_ path: String, data: ScrollData, meta: Meta?) async throws -> Scroll

    /// List all paths under the given prefix.
    ///
    /// - Parameter prefix: The prefix to search under.
    /// - Returns: Array of matching paths.
    /// - Throws: `NineError` on failure.
    func list(_ prefix: String) async throws -> [String]

    /// Watch for changes matching the pattern.
    ///
    /// - Parameter pattern: Glob-style pattern (e.g., "/wallet/*").
    /// - Returns: Async stream of scrolls that change.
    func watch(_ pattern: String) -> AsyncStream<Scroll>

    /// Close the namespace and release resources.
    ///
    /// - Throws: `NineError` on failure.
    func close() async throws
}

// MARK: - Namespace Extensions

extension Namespace {
    /// Write a scroll directly.
    public func write(_ scroll: Scroll) async throws -> Scroll {
        try await write(scroll.key, data: scroll.data, meta: scroll.meta)
    }

    /// Write a dictionary to a path.
    public func write(
        _ path: String,
        _ dictionary: [String: ScrollData],
        schema: String? = nil
    ) async throws -> Scroll {
        let meta = schema.map { Meta(schema: $0) }
        return try await write(path, data: .object(dictionary), meta: meta)
    }

    /// Write any Encodable value to a path.
    public func write<T: Encodable>(
        _ path: String,
        value: T,
        schema: String? = nil
    ) async throws -> Scroll {
        let data = try ScrollData(encoding: value)
        let meta = schema.map { Meta(schema: $0) }
        return try await write(path, data: data, meta: meta)
    }

    /// Read and decode to a specific type.
    public func read<T: Decodable>(_ path: String, as type: T.Type) async throws -> T? {
        guard let scroll = try await read(path) else { return nil }
        return try scroll.data.decode(as: type)
    }

    /// Check if a path exists.
    public func exists(_ path: String) async throws -> Bool {
        try await read(path) != nil
    }

    /// Delete a path by writing null.
    public func delete(_ path: String) async throws {
        _ = try await write(path, data: .null, meta: Meta(schema: "deleted"))
    }
}

// MARK: - Path Utilities

/// Path manipulation utilities for Nine S.
public enum NinePath {
    /// Normalize a path (ensure leading slash, no trailing slash except root).
    public static func normalize(_ path: String) -> String {
        var normalized = path.trimmingCharacters(in: .whitespaces)

        // Ensure leading slash
        if !normalized.hasPrefix("/") {
            normalized = "/" + normalized
        }

        // Remove trailing slash (except for root)
        if normalized.count > 1 && normalized.hasSuffix("/") {
            normalized = String(normalized.dropLast())
        }

        // Collapse multiple slashes
        while normalized.contains("//") {
            normalized = normalized.replacingOccurrences(of: "//", with: "/")
        }

        return normalized
    }

    /// Get the parent path.
    public static func parent(_ path: String) -> String {
        let normalized = normalize(path)
        guard normalized != "/" else { return "/" }

        let components = normalized.split(separator: "/")
        guard components.count > 1 else { return "/" }

        return "/" + components.dropLast().joined(separator: "/")
    }

    /// Get the last component (name) of a path.
    public static func name(_ path: String) -> String {
        let normalized = normalize(path)
        guard normalized != "/" else { return "" }

        return String(normalized.split(separator: "/").last ?? "")
    }

    /// Join path components.
    public static func join(_ components: String...) -> String {
        let joined = components.joined(separator: "/")
        return normalize(joined)
    }

    /// Check if a path matches a glob pattern.
    ///
    /// Supports:
    /// - `*` matches any single path segment
    /// - `**` matches any number of segments
    /// - Literal segments match exactly
    public static func matches(_ path: String, pattern: String) -> Bool {
        let pathComponents = normalize(path).split(separator: "/").map(String.init)
        let patternComponents = normalize(pattern).split(separator: "/").map(String.init)

        return matchComponents(pathComponents, patternComponents)
    }

    private static func matchComponents(_ path: [String], _ pattern: [String]) -> Bool {
        var pi = 0  // path index
        var pti = 0 // pattern index

        while pi < path.count && pti < pattern.count {
            let patternPart = pattern[pti]

            if patternPart == "**" {
                // ** matches zero or more segments
                if pti == pattern.count - 1 {
                    return true  // ** at end matches everything
                }
                // Try matching rest of pattern at each position
                for i in pi...path.count {
                    if matchComponents(Array(path[i...]), Array(pattern[(pti + 1)...])) {
                        return true
                    }
                }
                return false
            } else if patternPart == "*" {
                // * matches exactly one segment
                pi += 1
                pti += 1
            } else if patternPart == path[pi] {
                // Literal match
                pi += 1
                pti += 1
            } else {
                return false
            }
        }

        // Handle trailing ** or both exhausted
        while pti < pattern.count && pattern[pti] == "**" {
            pti += 1
        }

        return pi == path.count && pti == pattern.count
    }

    /// Check if a path starts with a prefix.
    public static func hasPrefix(_ path: String, prefix: String) -> Bool {
        let normalizedPath = normalize(path)
        let normalizedPrefix = normalize(prefix)

        if normalizedPrefix == "/" {
            return true
        }

        return normalizedPath == normalizedPrefix ||
               normalizedPath.hasPrefix(normalizedPrefix + "/")
    }

    /// Strip a prefix from a path.
    public static func stripPrefix(_ path: String, prefix: String) -> String {
        let normalizedPath = normalize(path)
        let normalizedPrefix = normalize(prefix)

        if normalizedPrefix == "/" {
            return normalizedPath
        }

        if normalizedPath == normalizedPrefix {
            return "/"
        }

        if normalizedPath.hasPrefix(normalizedPrefix + "/") {
            return String(normalizedPath.dropFirst(normalizedPrefix.count))
        }

        return normalizedPath
    }

    /// Add a prefix to a path.
    public static func addPrefix(_ path: String, prefix: String) -> String {
        let normalizedPath = normalize(path)
        let normalizedPrefix = normalize(prefix)

        if normalizedPrefix == "/" {
            return normalizedPath
        }

        if normalizedPath == "/" {
            return normalizedPrefix
        }

        return normalizedPrefix + normalizedPath
    }
}
