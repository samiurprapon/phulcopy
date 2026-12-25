/*
 Base32Tests.swift
 PhulcopyTests

 RFC 4648 decoding and setup-key normalization.
*/

import XCTest

@testable import Phulcopy

final class Base32Tests: XCTestCase {
  func testDecodeKnownVectors() {
    XCTAssertEqual(Base32.decode("GEZDGNBVGY3TQOJQ"), Data("1234567890".utf8))
    XCTAssertEqual(Base32.decode("JBSWY3DP"), Data("Hello".utf8))
    XCTAssertEqual(Base32.decode("JBSWY3DPEH"), Data("Hello!".utf8))
  }

  func testNormalizeStripsSeparatorsAndPadding() {
    XCTAssertEqual(Base32.normalize("gezd gnbv-gy3tqojq=="), "GEZDGNBVGY3TQOJQ")
    XCTAssertEqual(Base32.normalize("jbsw\tY3dp"), "JBSWY3DP")
  }

  func testDecodeRejectsInvalidInput() {
    XCTAssertNil(Base32.decode(""))
    XCTAssertNil(Base32.decode("0189"))  // digits outside alphabet
    XCTAssertNil(Base32.decode("ABCD-EF"))  // separator survives decode path
  }

  func testDecodeShortKeyProducesFewerBytes() {
    // 2 chars = 10 bits = 1 byte, remainder dropped.
    XCTAssertEqual(Base32.decode("AA"), Data([0]))
    XCTAssertEqual(Base32.decode("AAAA"), Data([0, 0]))
  }
}
