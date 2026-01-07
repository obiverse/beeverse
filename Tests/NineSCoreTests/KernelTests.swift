// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

import XCTest
@testable import NineSCore

final class KernelTests: XCTestCase {

    func testMountAndRead() async throws {
        let kernel = Kernel()
        let memory = MemoryNamespace()

        await kernel.mount("/test", memory)

        // Write to memory namespace
        _ = try await memory.write("/greeting", data: .string("Hello"), meta: nil)

        // Read via kernel
        let scroll = try await kernel.read("/test/greeting")

        XCTAssertNotNil(scroll)
        XCTAssertEqual(scroll?.data.stringValue, "Hello")
        XCTAssertEqual(scroll?.key, "/test/greeting") // Path should be restored
    }

    func testMountAndWrite() async throws {
        let kernel = Kernel()
        let memory = MemoryNamespace()

        await kernel.mount("/data", memory)

        // Write via kernel
        let scroll = try await kernel.write("/data/users/alice", data: [
            "name": .string("Alice"),
            "email": .string("alice@example.com")
        ])

        XCTAssertEqual(scroll.key, "/data/users/alice")
        XCTAssertEqual(scroll.data["name"]?.stringValue, "Alice")

        // Verify in memory namespace
        let direct = try await memory.read("/users/alice")
        XCTAssertNotNil(direct)
        XCTAssertEqual(direct?.data["email"]?.stringValue, "alice@example.com")
    }

    func testLongestPrefixMatch() async throws {
        let kernel = Kernel()
        let root = MemoryNamespace()
        let specific = MemoryNamespace()

        await kernel.mount("/", root)
        await kernel.mount("/api/v1", specific)

        // Write to root
        _ = try await kernel.write("/general", data: .string("root data"))

        // Write to specific
        _ = try await kernel.write("/api/v1/users", data: .string("specific data"))

        // Read from root
        let rootData = try await kernel.read("/general")
        XCTAssertEqual(rootData?.data.stringValue, "root data")

        // Read from specific (longer prefix should match)
        let specificData = try await kernel.read("/api/v1/users")
        XCTAssertEqual(specificData?.data.stringValue, "specific data")

        // Verify data went to correct namespace
        let fromRoot = try await root.read("/api/v1/users")
        XCTAssertNil(fromRoot) // Should NOT be in root

        let fromSpecific = try await specific.read("/users")
        XCTAssertNotNil(fromSpecific) // Should be in specific
    }

    func testList() async throws {
        let kernel = Kernel()
        let memory = MemoryNamespace()

        await kernel.mount("/db", memory)

        // Write some data
        _ = try await kernel.write("/db/users/alice", data: .int(1))
        _ = try await kernel.write("/db/users/bob", data: .int(2))
        _ = try await kernel.write("/db/posts/1", data: .int(100))

        // List under /db/users
        let users = try await kernel.list("/db/users")
        XCTAssertEqual(users.sorted(), ["/db/users/alice", "/db/users/bob"])

        // List under /db
        let all = try await kernel.list("/db")
        XCTAssertEqual(all.count, 3)
    }

    func testUnmount() async throws {
        let kernel = Kernel()
        let memory = MemoryNamespace()

        await kernel.mount("/test", memory)
        _ = try await kernel.write("/test/data", data: .string("hello"))

        // Verify mount exists
        XCTAssertTrue(await kernel.hasMountFor("/test/data"))

        // Unmount
        let unmounted = await kernel.unmount("/test")
        XCTAssertNotNil(unmounted)

        // Verify mount is gone
        XCTAssertFalse(await kernel.hasMountFor("/test/data"))
    }

    func testClose() async throws {
        let kernel = Kernel()
        let memory = MemoryNamespace()

        await kernel.mount("/test", memory)
        _ = try await kernel.write("/test/data", data: .string("hello"))

        // Close kernel
        try await kernel.close()

        // Operations should fail
        do {
            _ = try await kernel.read("/test/data")
            XCTFail("Expected error after close")
        } catch {
            XCTAssertTrue(error is NineError)
        }
    }
}
