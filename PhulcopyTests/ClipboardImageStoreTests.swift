/*
 ClipboardImageStoreTests.swift
 Phulcopy

 File-backed image payload store: write/read round-trip, size accounting,
 and orphan sweeping. Runs against an isolated store directory.
*/

import XCTest
@testable import Phulcopy

@MainActor
final class ClipboardImageStoreTests: StoreIsolatingTestCase {

	func testWriteReadRoundTrip() throws {
		let payload = Data((0..<256).map { UInt8($0 % 251) })
		let fileName = try XCTUnwrap(ClipboardImageStore.write(payload))
		XCTAssertTrue(fileName.hasSuffix(".png"))
		XCTAssertEqual(ClipboardImageStore.read(fileName: fileName), payload)
	}

	func testReadMissingFileReturnsNil() {
		XCTAssertNil(ClipboardImageStore.read(fileName: "00000000-0000-0000-0000-000000000000.png"))
	}

	func testFileSizeMatchesWrittenByteCount() throws {
		let payload = Data(repeating: 7, count: 1024)
		let fileName = try XCTUnwrap(ClipboardImageStore.write(payload))
		XCTAssertEqual(ClipboardImageStore.fileSize(fileName: fileName), 1024)
	}

	func testFileSizeMissingFileIsZero() {
		XCTAssertEqual(ClipboardImageStore.fileSize(fileName: "missing.png"), 0)
	}

	func testTotalBytesReflectsWrittenFile() throws {
		XCTAssertEqual(ClipboardImageStore.totalBytes(), 0)
		let fileName = try XCTUnwrap(ClipboardImageStore.write(Data(repeating: 1, count: 512)))
		XCTAssertEqual(ClipboardImageStore.totalBytes(), 512)
	}

	func testSweepDeletesUnreferencedKeepsReferenced() throws {
		let keptName = try XCTUnwrap(ClipboardImageStore.write(Data([1])))
		let droppedName = try XCTUnwrap(ClipboardImageStore.write(Data([2])))
		ClipboardImageStore.sweep(keepingReferenced: [keptName])
		XCTAssertNotNil(ClipboardImageStore.read(fileName: keptName))
		XCTAssertNil(ClipboardImageStore.read(fileName: droppedName))
	}
}
