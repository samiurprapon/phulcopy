/*
 ClipboardItemTests.swift
 PhulcopyTests

 Display truncation, image-item detection, caption formatting, and the
 id/favorite-only equality used for row diffing.
*/

import XCTest
@testable import Phulcopy

final class ClipboardItemTests: XCTestCase {
	func testDisplayContentTrimsWhitespace() {
		let item = ClipboardItem(content: "  hello world\n\n", timestamp: Date())
		XCTAssertEqual(item.displayContent, "hello world")
	}

	func testDisplayContentTruncatesAtLimit() {
		let long = String(repeating: "a", count: AppConstants.Clipboard.maxDisplayLength + 10)
		let item = ClipboardItem(content: long, timestamp: Date())
		let expected = String(repeating: "a", count: AppConstants.Clipboard.maxDisplayLength) + "..."
		XCTAssertEqual(item.displayContent, expected)
	}

	func testDisplayContentAtExactLimitIsNotTruncated() {
		let exact = String(repeating: "a", count: AppConstants.Clipboard.maxDisplayLength)
		let item = ClipboardItem(content: exact, timestamp: Date())
		XCTAssertEqual(item.displayContent, exact)
		XCTAssertFalse(item.displayContent.hasSuffix("..."))
	}

	func testIsImageItem() {
		XCTAssertFalse(ClipboardItem(content: "text", timestamp: Date()).isImageItem)
		XCTAssertTrue(ClipboardItem(content: "text", timestamp: Date(), imageData: Data([1])).isImageItem)
		XCTAssertTrue(ClipboardItem(content: "text", timestamp: Date(), imageFileName: "img.png").isImageItem)
	}

	func testImageCaption() {
		XCTAssertEqual(ClipboardItem.imageCaption(width: 3024, height: 1964), "Image 3024 x 1964")
	}

	func testEqualityIgnoresContentButNotFavoriteState() {
		let base = ClipboardItem(content: "a", timestamp: Date())
		var sameID = base
		sameID.isFavorite = true
		var contentChanged = base
		contentChanged = ClipboardItem(content: "different", timestamp: Date())
		contentChanged.id = base.id

		XCTAssertNotEqual(base, sameID) // favorite flip must invalidate row
		XCTAssertEqual(base, contentChanged) // content is immutable post-init
	}
}
