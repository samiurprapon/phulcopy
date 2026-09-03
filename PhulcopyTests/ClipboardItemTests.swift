/*
 ClipboardItemTests.swift
 Phulcopy

 Display truncation, image helpers, equality semantics, and Codable round-trip.
*/

import XCTest
@testable import Phulcopy

@MainActor
final class ClipboardItemTests: XCTestCase {

	// MARK: - displayContent

	func testDisplayContentShortPassthrough() {
		XCTAssertEqual(textItem("hello").displayContent, "hello")
	}

	func testDisplayContentTrimsSurroundingWhitespace() {
		XCTAssertEqual(textItem("  hi\n").displayContent, "hi")
	}

	func testDisplayContentTruncatesPastSixtyChars() {
		let long = String(repeating: "a", count: 70)
		XCTAssertEqual(textItem(long).displayContent, String(repeating: "a", count: 60) + "...")
	}

	func testDisplayContentExactlySixtyCharsNoEllipsis() {
		let exact = String(repeating: "a", count: 60)
		XCTAssertEqual(textItem(exact).displayContent, exact)
	}

	private func textItem(_ content: String) -> ClipboardItem {
		ClipboardItem(content: content, timestamp: Date())
	}

	// MARK: - Image helpers

	func testImageCaptionFormat() {
		XCTAssertEqual(ClipboardItem.imageCaption(width: 3024, height: 1964), "Image 3024 x 1964")
	}

	func testIsImageItemFalseForTextOnly() {
		XCTAssertFalse(ClipboardItem(content: "hi", timestamp: Date()).isImageItem)
	}

	func testIsImageItemTrueForInlineDataOrFileName() {
		let inline = ClipboardItem(content: "img", timestamp: Date(), imageData: Data([1]))
		let diskBacked = ClipboardItem(content: "img", timestamp: Date(), imageFileName: "x.png")
		XCTAssertTrue(inline.isImageItem)
		XCTAssertTrue(diskBacked.isImageItem)
	}

	// MARK: - Equality

	func testEqualityComparesOnlyIdAndFavoriteState() throws {
		let base = ClipboardItem(content: "one", timestamp: Date())
		// Same-id copy via encode/decode — the only way to build one, since
		// `==` keys on id and freshly constructed items get fresh ids.
		let clone = try JSONDecoder().decode(ClipboardItem.self, from: JSONEncoder().encode(base))
		XCTAssertEqual(base, clone)

		var favorited = clone
		favorited.isFavorite = true
		XCTAssertNotEqual(base, favorited)
	}

	// MARK: - Codable

	func testCodableRoundTripPreservesAllFields() throws {
		let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
		let item = ClipboardItem(
			content: "Image 2 x 2",
			timestamp: timestamp,
			isFavorite: true,
			imageData: Data([0x89, 0x50]),
			imageFileName: "abc.png",
			filePaths: ["/tmp/a.txt", "/tmp/b.txt"]
		)
		let decoded = try JSONDecoder().decode(ClipboardItem.self, from: JSONEncoder().encode(item))

		XCTAssertEqual(decoded.id, item.id)
		XCTAssertEqual(decoded.content, item.content)
		XCTAssertEqual(decoded.timestamp.timeIntervalSince1970, timestamp.timeIntervalSince1970, accuracy: 0.001)
		XCTAssertEqual(decoded.isFavorite, item.isFavorite)
		XCTAssertEqual(decoded.imageData, item.imageData)
		XCTAssertEqual(decoded.imageFileName, item.imageFileName)
		XCTAssertEqual(decoded.filePaths, item.filePaths)
	}
}
