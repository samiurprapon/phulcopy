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

  func testDisplayContentHandlesBlankAndMultiScalarText() {
    func display(_ content: String) -> String {
      ClipboardItem(content: content, timestamp: Date()).displayContent
    }
    let limit = AppConstants.Clipboard.maxDisplayLength
    let family = "👨‍👩‍👧‍👦"

    XCTAssertEqual(display(""), "")
    XCTAssertEqual(display(" \n\t\r\n"), "")
    XCTAssertEqual(display("a" + String(repeating: " ", count: limit * 2)), "a")
    XCTAssertEqual(display(String(repeating: family, count: limit)), String(repeating: family, count: limit))
    XCTAssertEqual(
      display(String(repeating: family, count: limit + 1)), String(repeating: family, count: limit) + "...")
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
    contentChanged = ClipboardItem(content: "different", timestamp: base.timestamp)
    contentChanged.id = base.id
    var copiedAgain = ClipboardItem(content: "a", timestamp: base.timestamp.addingTimeInterval(60))
    copiedAgain.id = base.id

    XCTAssertNotEqual(base, sameID)  // favorite flip must invalidate row
    XCTAssertEqual(base, contentChanged)  // content never changes for an id
    XCTAssertNotEqual(base, copiedAgain)  // the row must show the new time
  }

  @MainActor
  func testTimeAgoTracksReferenceDateAndRowEqualityInvalidatesOnDateChange() {
    let created = Date(timeIntervalSince1970: 1_700_000_000)
    let later = created.addingTimeInterval(3600)
    let item = ClipboardItem(content: "hello", timestamp: created)

    XCTAssertNotEqual(item.timeAgo(relativeTo: created), item.timeAgo(relativeTo: later))

    let rowAtOpen1 = ClipboardItemRow(
      item: item, index: 0, isActive: false, pasteAfterCopy: false, referenceDate: created, onSelect: {}
    )
    let rowSameDate = ClipboardItemRow(
      item: item, index: 0, isActive: false, pasteAfterCopy: false, referenceDate: created, onSelect: {}
    )
    let rowAtOpen2 = ClipboardItemRow(
      item: item, index: 0, isActive: false, pasteAfterCopy: false, referenceDate: later, onSelect: {}
    )

    XCTAssertEqual(rowAtOpen1, rowSameDate)
    XCTAssertNotEqual(rowAtOpen1, rowAtOpen2)
  }
}
