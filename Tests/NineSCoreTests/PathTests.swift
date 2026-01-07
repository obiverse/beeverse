// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

import XCTest
@testable import NineSCore

final class PathTests: XCTestCase {

    func testNormalize() {
        XCTAssertEqual(NinePath.normalize("foo/bar"), "/foo/bar")
        XCTAssertEqual(NinePath.normalize("/foo/bar/"), "/foo/bar")
        XCTAssertEqual(NinePath.normalize("//foo//bar"), "/foo/bar")
        XCTAssertEqual(NinePath.normalize("/"), "/")
        XCTAssertEqual(NinePath.normalize(""), "/")
    }

    func testParent() {
        XCTAssertEqual(NinePath.parent("/foo/bar/baz"), "/foo/bar")
        XCTAssertEqual(NinePath.parent("/foo/bar"), "/foo")
        XCTAssertEqual(NinePath.parent("/foo"), "/")
        XCTAssertEqual(NinePath.parent("/"), "/")
    }

    func testName() {
        XCTAssertEqual(NinePath.name("/foo/bar/baz"), "baz")
        XCTAssertEqual(NinePath.name("/foo"), "foo")
        XCTAssertEqual(NinePath.name("/"), "")
    }

    func testJoin() {
        XCTAssertEqual(NinePath.join("/foo", "bar"), "/foo/bar")
        XCTAssertEqual(NinePath.join("/foo/", "/bar"), "/foo/bar")
        XCTAssertEqual(NinePath.join("foo", "bar", "baz"), "/foo/bar/baz")
    }

    func testHasPrefix() {
        XCTAssertTrue(NinePath.hasPrefix("/foo/bar", prefix: "/foo"))
        XCTAssertTrue(NinePath.hasPrefix("/foo/bar", prefix: "/foo/bar"))
        XCTAssertTrue(NinePath.hasPrefix("/foo/bar", prefix: "/"))
        XCTAssertFalse(NinePath.hasPrefix("/foobar", prefix: "/foo"))
        XCTAssertFalse(NinePath.hasPrefix("/foo", prefix: "/foo/bar"))
    }

    func testStripPrefix() {
        XCTAssertEqual(NinePath.stripPrefix("/foo/bar/baz", prefix: "/foo"), "/bar/baz")
        XCTAssertEqual(NinePath.stripPrefix("/foo/bar", prefix: "/foo/bar"), "/")
        XCTAssertEqual(NinePath.stripPrefix("/foo/bar", prefix: "/"), "/foo/bar")
        XCTAssertEqual(NinePath.stripPrefix("/other", prefix: "/foo"), "/other")
    }

    func testAddPrefix() {
        XCTAssertEqual(NinePath.addPrefix("/bar/baz", prefix: "/foo"), "/foo/bar/baz")
        XCTAssertEqual(NinePath.addPrefix("/bar", prefix: "/"), "/bar")
        XCTAssertEqual(NinePath.addPrefix("/", prefix: "/foo"), "/foo")
    }

    func testMatches() {
        // Exact match
        XCTAssertTrue(NinePath.matches("/foo/bar", pattern: "/foo/bar"))

        // Single wildcard
        XCTAssertTrue(NinePath.matches("/foo/bar", pattern: "/foo/*"))
        XCTAssertTrue(NinePath.matches("/foo/baz", pattern: "/foo/*"))
        XCTAssertFalse(NinePath.matches("/foo/bar/baz", pattern: "/foo/*"))

        // Double wildcard
        XCTAssertTrue(NinePath.matches("/foo/bar", pattern: "/foo/**"))
        XCTAssertTrue(NinePath.matches("/foo/bar/baz", pattern: "/foo/**"))
        XCTAssertTrue(NinePath.matches("/foo/bar/baz/qux", pattern: "/foo/**"))

        // Mixed
        XCTAssertTrue(NinePath.matches("/foo/bar/baz", pattern: "/foo/*/baz"))
        XCTAssertFalse(NinePath.matches("/foo/bar/qux", pattern: "/foo/*/baz"))

        // Root patterns
        XCTAssertTrue(NinePath.matches("/foo", pattern: "/*"))
        XCTAssertTrue(NinePath.matches("/foo/bar", pattern: "/**"))
    }
}
