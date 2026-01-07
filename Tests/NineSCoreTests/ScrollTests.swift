// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

import XCTest
@testable import NineSCore

final class ScrollTests: XCTestCase {

    func testScrollCreation() {
        let scroll = Scroll(
            key: "/test/path",
            data: .string("Hello, World!"),
            meta: Meta(schema: "test/string@v1")
        )

        XCTAssertEqual(scroll.key, "/test/path")
        XCTAssertEqual(scroll.data.stringValue, "Hello, World!")
        XCTAssertEqual(scroll.meta?.schema, "test/string@v1")
    }

    func testScrollWithDictionary() {
        let scroll = Scroll(
            key: "/wallet/balance",
            [
                "confirmed": .int(100000),
                "pending": .int(5000)
            ]
        )

        XCTAssertEqual(scroll.data["confirmed"]?.intValue, 100000)
        XCTAssertEqual(scroll.data["pending"]?.intValue, 5000)
    }

    func testScrollDataLiterals() {
        let null: ScrollData = nil
        let bool: ScrollData = true
        let int: ScrollData = 42
        let double: ScrollData = 3.14
        let string: ScrollData = "hello"
        let array: ScrollData = [1, 2, 3]
        let object: ScrollData = ["key": "value"]

        XCTAssertTrue(null.isNull)
        XCTAssertEqual(bool.boolValue, true)
        XCTAssertEqual(int.intValue, 42)
        XCTAssertEqual(double.doubleValue, 3.14)
        XCTAssertEqual(string.stringValue, "hello")
        XCTAssertEqual(array.arrayValue?.count, 3)
        XCTAssertEqual(object["key"]?.stringValue, "value")
    }

    func testScrollCodable() throws {
        let original = Scroll(
            key: "/test",
            [
                "name": .string("Alice"),
                "age": .int(30),
                "active": .bool(true)
            ],
            meta: Meta(schema: "test/user@v1", version: 1)
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(original)

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(Scroll.self, from: data)

        XCTAssertEqual(decoded.key, original.key)
        XCTAssertEqual(decoded.data["name"]?.stringValue, "Alice")
        XCTAssertEqual(decoded.data["age"]?.intValue, 30)
        XCTAssertEqual(decoded.meta?.schema, "test/user@v1")
    }

    func testErrorScroll() {
        let error = Scroll.error("Something went wrong", code: "validation")

        XCTAssertTrue(error.isError)
        XCTAssertEqual(error.errorMessage, "Something went wrong")
        XCTAssertEqual(error.data["code"]?.stringValue, "validation")
    }

    func testMetaVersionIncrement() {
        let meta = Meta(schema: "test", version: 1)
        let incremented = meta.incrementVersion()

        XCTAssertEqual(incremented.version, 2)
        XCTAssertEqual(incremented.schema, "test")
        XCTAssertNil(incremented.signature) // Should be cleared
    }
}
