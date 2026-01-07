// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # Kernel - The Mount Table Router
///
/// The Kernel composes namespaces into a unified filesystem-like hierarchy.
/// It routes operations to the appropriate namespace based on path prefix.
///
/// > "The Kernel routes. Namespaces implement. This is polymorphism through interface."
///
/// ## Mount Table
///
/// ```swift
/// let kernel = Kernel()
/// await kernel.mount("/wallet", walletNamespace)
/// await kernel.mount("/vault", vaultNamespace)
/// await kernel.mount("/identity", identityNamespace)
///
/// // Now all operations route to the correct namespace:
/// let balance = try await kernel.read("/wallet/balance")
/// let secret = try await kernel.read("/vault/notes/secret")
/// let npub = try await kernel.read("/identity/npub")
/// ```
///
/// ## Routing Algorithm
///
/// Longest-prefix match with segment-boundary security:
/// - `/foo` matches `/foo/bar` but NOT `/foobar`
/// - Longer paths take precedence
///
/// ## Path Translation
///
/// When routing to a child namespace, the mount prefix is stripped:
/// - Request: `kernel.read("/wallet/balance")`
/// - Routes to: `walletNamespace.read("/balance")`
/// - Response path restored: `Scroll(key: "/wallet/balance", ...)`

import Foundation

// MARK: - Mount

/// A mount entry in the kernel's mount table.
struct Mount: Sendable {
    let path: String
    let namespace: any Namespace

    init(path: String, namespace: any Namespace) {
        self.path = NinePath.normalize(path)
        self.namespace = namespace
    }
}

// MARK: - Kernel

/// The central router that composes namespaces.
///
/// The Kernel itself implements `Namespace`, enabling recursive composition.
/// A kernel can be mounted as a namespace in another kernel.
public actor Kernel: Namespace {
    /// The mount table, sorted by path length (longest first).
    private var mounts: [Mount] = []

    /// Whether the kernel has been closed.
    private var isClosed = false

    /// Watch continuations for fan-out.
    private var watchContinuations: [String: [AsyncStream<Scroll>.Continuation]] = [:]

    /// Create a new empty kernel.
    public init() {}

    // MARK: - Mount Operations

    /// Mount a namespace at the given path.
    ///
    /// - Parameters:
    ///   - path: The mount point (e.g., "/wallet").
    ///   - namespace: The namespace to mount.
    ///
    /// If a namespace is already mounted at this exact path, it is replaced.
    public func mount(_ path: String, _ namespace: any Namespace) {
        let normalizedPath = NinePath.normalize(path)

        // Remove existing mount at same path
        mounts.removeAll { $0.path == normalizedPath }

        // Add new mount
        mounts.append(Mount(path: normalizedPath, namespace: namespace))

        // Sort by path length (longest first) for longest-prefix match
        mounts.sort { $0.path.count > $1.path.count }
    }

    /// Unmount a namespace at the given path.
    ///
    /// - Parameter path: The mount point to unmount.
    /// - Returns: The unmounted namespace, or nil if not found.
    @discardableResult
    public func unmount(_ path: String) -> (any Namespace)? {
        let normalizedPath = NinePath.normalize(path)
        guard let index = mounts.firstIndex(where: { $0.path == normalizedPath }) else {
            return nil
        }
        let mount = mounts.remove(at: index)
        return mount.namespace
    }

    /// Get all mount points.
    public var mountPoints: [String] {
        mounts.map(\.path)
    }

    // MARK: - Routing

    /// Find the namespace and sub-path for a given path.
    private func route(_ path: String) -> (namespace: any Namespace, subPath: String)? {
        let normalizedPath = NinePath.normalize(path)

        // Find first mount that matches (already sorted by length)
        for mount in mounts {
            if NinePath.hasPrefix(normalizedPath, prefix: mount.path) {
                let subPath = NinePath.stripPrefix(normalizedPath, prefix: mount.path)
                return (mount.namespace, subPath)
            }
        }

        return nil
    }

    /// Restore the mount prefix to a scroll's path.
    private func restorePath(_ scroll: Scroll, mountPath: String) -> Scroll {
        let fullPath = NinePath.addPrefix(scroll.key, prefix: mountPath)
        return Scroll(key: fullPath, data: scroll.data, meta: scroll.meta)
    }

    // MARK: - Namespace Implementation

    public func read(_ path: String) async throws -> Scroll? {
        guard !isClosed else { throw NineError.closed }

        guard let (namespace, subPath) = route(path) else {
            return nil
        }

        guard let scroll = try await namespace.read(subPath) else {
            return nil
        }

        // Restore full path in response
        let mountPath = NinePath.normalize(path).replacingOccurrences(
            of: subPath,
            with: ""
        )
        return restorePath(scroll, mountPath: String(mountPath.dropLast(subPath.count == 1 ? 0 : 0)))
    }

    public func write(_ path: String, data: ScrollData, meta: Meta?) async throws -> Scroll {
        guard !isClosed else { throw NineError.closed }

        guard let (namespace, subPath) = route(path) else {
            throw NineError.notFound("No namespace mounted for path: \(path)")
        }

        let scroll = try await namespace.write(subPath, data: data, meta: meta)

        // Restore full path in response
        let normalizedPath = NinePath.normalize(path)
        let fullScroll = Scroll(key: normalizedPath, data: scroll.data, meta: scroll.meta)

        // Notify watchers
        await notifyWatchers(fullScroll)

        return fullScroll
    }

    public func list(_ prefix: String) async throws -> [String] {
        guard !isClosed else { throw NineError.closed }

        let normalizedPrefix = NinePath.normalize(prefix)
        var allPaths: [String] = []

        // Collect paths from all matching namespaces
        for mount in mounts {
            if NinePath.hasPrefix(normalizedPrefix, prefix: mount.path) {
                // Prefix is under this mount
                let subPrefix = NinePath.stripPrefix(normalizedPrefix, prefix: mount.path)
                let paths = try await mount.namespace.list(subPrefix)
                allPaths.append(contentsOf: paths.map { NinePath.addPrefix($0, prefix: mount.path) })
            } else if NinePath.hasPrefix(mount.path, prefix: normalizedPrefix) {
                // Mount is under the prefix - include the mount point itself
                allPaths.append(mount.path)
            }
        }

        return allPaths.sorted()
    }

    public func watch(_ pattern: String) -> AsyncStream<Scroll> {
        AsyncStream { continuation in
            Task {
                await self.addWatchContinuation(pattern: pattern, continuation: continuation)
            }

            continuation.onTermination = { @Sendable _ in
                Task {
                    await self.removeWatchContinuation(pattern: pattern, continuation: continuation)
                }
            }
        }
    }

    private func addWatchContinuation(pattern: String, continuation: AsyncStream<Scroll>.Continuation) {
        var continuations = watchContinuations[pattern] ?? []
        continuations.append(continuation)
        watchContinuations[pattern] = continuations
    }

    private func removeWatchContinuation(pattern: String, continuation: AsyncStream<Scroll>.Continuation) {
        // Note: In practice we'd need identity comparison; this is simplified
        watchContinuations[pattern]?.removeAll()
    }

    private func notifyWatchers(_ scroll: Scroll) async {
        for (pattern, continuations) in watchContinuations {
            if NinePath.matches(scroll.key, pattern: pattern) {
                for continuation in continuations {
                    continuation.yield(scroll)
                }
            }
        }
    }

    public func close() async throws {
        guard !isClosed else { return }
        isClosed = true

        // Close all watch streams
        for (_, continuations) in watchContinuations {
            for continuation in continuations {
                continuation.finish()
            }
        }
        watchContinuations.removeAll()

        // Close all mounted namespaces
        for mount in mounts {
            try await mount.namespace.close()
        }
        mounts.removeAll()
    }
}

// MARK: - Kernel Extensions

extension Kernel {
    /// Mount multiple namespaces at once.
    public func mount(_ pairs: (String, any Namespace)...) {
        for (path, namespace) in pairs {
            mount(path, namespace)
        }
    }

    /// Check if a path has a mounted namespace.
    public func hasMountFor(_ path: String) -> Bool {
        route(path) != nil
    }

    /// Get the mount path for a given path.
    public func mountPathFor(_ path: String) -> String? {
        let normalizedPath = NinePath.normalize(path)
        for mount in mounts {
            if NinePath.hasPrefix(normalizedPath, prefix: mount.path) {
                return mount.path
            }
        }
        return nil
    }
}
