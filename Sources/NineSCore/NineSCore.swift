// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # Nine S Core - The Frozen Protocol
///
/// > "Everything is a Scroll. Five operations. Frozen. Never a sixth."
///
/// Nine S is a protocol for sovereign computing. Inspired by Plan 9's
/// "everything is a file", Nine S goes further: everything is a Scroll -
/// a self-describing envelope that carries meaning through the system.
///
/// ## The Five Frozen Operations
///
/// Every namespace implements exactly five operations:
///
/// 1. `read(path)` → Know what exists
/// 2. `write(path, data)` → Create or update
/// 3. `list(prefix)` → Enumerate paths
/// 4. `watch(pattern)` → Observe changes
/// 5. `close()` → Release resources
///
/// There will never be a sixth. New capabilities emerge from new Namespaces,
/// never new operations.
///
/// ## Quick Start
///
/// ```swift
/// import NineSCore
///
/// // Create a kernel
/// let kernel = Kernel()
///
/// // Mount namespaces
/// await kernel.mount("/memory", MemoryNamespace())
///
/// // Use the unified interface
/// let scroll = try await kernel.write("/memory/greeting", data: "Hello, BeeVerse!")
/// print(scroll.data.stringValue!)  // "Hello, BeeVerse!"
///
/// // Watch for changes
/// for await change in kernel.watch("/memory/*") {
///     print("Changed: \(change.key)")
/// }
/// ```
///
/// ## Architecture Layers
///
/// ```
/// ┌─────────────────────────────────────────┐
/// │           Application Layer              │
/// │  (SwiftUI, Business Logic, UI State)    │
/// ├─────────────────────────────────────────┤
/// │              Kernel                      │
/// │    (Mount Table, Path Routing)          │
/// ├─────────────────────────────────────────┤
/// │           Namespaces                     │
/// │  Memory │ Vault │ Wallet │ Identity │ …  │
/// └─────────────────────────────────────────┘
/// ```
///
/// ## Design Philosophy
///
/// - **Categorical Imperative**: Code as if your pattern were universal law
/// - **SICP**: Use ≠ Representation (kernel routes, namespaces interpret)
/// - **Plan 9**: Everything has a path; composition via mount
/// - **Sovereignty**: Your data, your keys, your rules

// Re-export all public types
@_exported import Foundation

/// The Nine S version.
public let nineSVersion = "0.1.0"

/// Create a pre-configured kernel with common namespaces.
///
/// ```swift
/// let kernel = createKernel()
/// // Already has /memory mounted
/// ```
public func createKernel() async -> Kernel {
    let kernel = Kernel()
    await kernel.mount("/memory", MemoryNamespace())
    return kernel
}
