// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # MemoryNamespace - In-Memory Reference Implementation
///
/// A simple, fast namespace that stores scrolls in memory.
/// Perfect for testing, caching, and ephemeral data.
///
/// ## Thread Safety
///
/// Uses Swift actor isolation for safe concurrent access.
///
/// ## Usage
///
/// ```swift
/// let memory = MemoryNamespace()
///
/// // Write
/// let scroll = try await memory.write("/users/alice", data: [
///     "name": "Alice",
///     "email": "alice@example.com"
/// ])
///
/// // Read
/// let user = try await memory.read("/users/alice")
///
/// // List
/// let users = try await memory.list("/users")  // ["/users/alice"]
///
/// // Watch
/// for await change in memory.watch("/users/*") {
///     print("User changed: \(change.key)")
/// }
/// ```

import Foundation
import CryptoKit

// MARK: - MemoryNamespace

/// In-memory namespace implementation.
///
/// All data is stored in a dictionary. Data is lost when the namespace is closed
/// or the process terminates.
public actor MemoryNamespace: Namespace {
    /// Storage for scrolls.
    private var scrolls: [String: Scroll] = [:]

    /// Version counter for each path.
    private var versions: [String: UInt64] = [:]

    /// Watch continuations.
    private var watchers: [String: [AsyncStream<Scroll>.Continuation]] = [:]

    /// Whether the namespace is closed.
    private var isClosed = false

    /// Create a new empty memory namespace.
    public init() {}

    /// Create a memory namespace with initial data.
    public init(initial: [String: ScrollData]) {
        for (path, data) in initial {
            let normalized = NinePath.normalize(path)
            let scroll = Scroll(key: normalized, data: data, meta: Meta(version: 1))
            scrolls[normalized] = scroll
            versions[normalized] = 1
        }
    }

    // MARK: - Namespace Implementation

    public func read(_ path: String) async throws -> Scroll? {
        guard !isClosed else { throw NineError.closed }
        let normalized = NinePath.normalize(path)
        return scrolls[normalized]
    }

    public func write(_ path: String, data: ScrollData, meta: Meta?) async throws -> Scroll {
        guard !isClosed else { throw NineError.closed }

        let normalized = NinePath.normalize(path)

        // Increment version
        let version = (versions[normalized] ?? 0) + 1
        versions[normalized] = version

        // Compute hash
        let hash = computeHash(key: normalized, data: data)

        // Create metadata
        let finalMeta = Meta(
            schema: meta?.schema,
            version: version,
            hash: hash,
            time: UInt64(Date().timeIntervalSince1970 * 1000),
            from: meta?.from,
            to: meta?.to,
            signature: meta?.signature
        )

        // Create and store scroll
        let scroll = Scroll(key: normalized, data: data, meta: finalMeta)
        scrolls[normalized] = scroll

        // Notify watchers
        notifyWatchers(scroll)

        return scroll
    }

    public func list(_ prefix: String) async throws -> [String] {
        guard !isClosed else { throw NineError.closed }

        let normalized = NinePath.normalize(prefix)

        return scrolls.keys
            .filter { NinePath.hasPrefix($0, prefix: normalized) }
            .sorted()
    }

    public func watch(_ pattern: String) -> AsyncStream<Scroll> {
        AsyncStream { continuation in
            Task {
                await self.addWatcher(pattern: pattern, continuation: continuation)
            }

            continuation.onTermination = { @Sendable _ in
                Task {
                    await self.removeWatcher(pattern: pattern)
                }
            }
        }
    }

    public func close() async throws {
        guard !isClosed else { return }
        isClosed = true

        // Finish all watchers
        for (_, continuations) in watchers {
            for continuation in continuations {
                continuation.finish()
            }
        }
        watchers.removeAll()

        // Clear data
        scrolls.removeAll()
        versions.removeAll()
    }

    // MARK: - Watch Helpers

    private func addWatcher(pattern: String, continuation: AsyncStream<Scroll>.Continuation) {
        var list = watchers[pattern] ?? []
        list.append(continuation)
        watchers[pattern] = list
    }

    private func removeWatcher(pattern: String) {
        watchers[pattern] = nil
    }

    private func notifyWatchers(_ scroll: Scroll) {
        for (pattern, continuations) in watchers {
            if NinePath.matches(scroll.key, pattern: pattern) {
                for continuation in continuations {
                    continuation.yield(scroll)
                }
            }
        }
    }

    // MARK: - Hash Computation

    private func computeHash(key: String, data: ScrollData) -> String {
        // Hash key + JSON(data)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        guard let jsonData = try? encoder.encode(data) else {
            return ""
        }

        var combined = Data(key.utf8)
        combined.append(jsonData)

        let digest = SHA256.hash(data: combined)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Inspection

    /// Get all stored paths (for debugging).
    public var allPaths: [String] {
        scrolls.keys.sorted()
    }

    /// Get the number of stored scrolls.
    public var count: Int {
        scrolls.count
    }

    /// Clear all data (for testing).
    public func clear() {
        scrolls.removeAll()
        versions.removeAll()
    }
}

// MARK: - MemoryNamespace Convenience

extension MemoryNamespace {
    /// Seed the namespace with test data.
    public func seed(_ pairs: (String, ScrollData)...) async throws {
        for (path, data) in pairs {
            _ = try await write(path, data: data, meta: nil)
        }
    }

    /// Dump all scrolls (for debugging).
    public func dump() -> [String: Scroll] {
        scrolls
    }
}
