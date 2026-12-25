/*
	ClipboardSensitivityTests.swift
	PhulcopyTests

	Copies marked secret or short-lived must not be captured.
*/

import AppKit
import XCTest

@testable import Phulcopy

final class ClipboardSensitivityTests: XCTestCase {
  func testConcealedAndTransientAreSensitive() {
    for name in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
      XCTAssertTrue(PasteboardReader.isSensitive(types: [.string, NSPasteboard.PasteboardType(name)]), name)
    }
  }

  func testOrdinaryTypesAreNotSensitive() {
    XCTAssertFalse(PasteboardReader.isSensitive(types: [.string, .png, .fileURL]))
    XCTAssertFalse(PasteboardReader.isSensitive(types: []))
  }
}
