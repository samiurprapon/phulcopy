/*
 StorageMeterTests.swift
 PhulcopyTests

 Eviction must free the oldest items first, never favorites, and count shared items correctly.
*/

import XCTest

@testable import Phulcopy

@MainActor
final class StorageMeterTests: XCTestCase {
  /// Inline bytes, so the size is exact and no file is written.
  private func image(bytes: Int, isFavorite: Bool = false) -> ClipboardItem {
    ClipboardItem(
      content: "Image", timestamp: Date(), isFavorite: isFavorite, imageData: Data(count: bytes)
    )
  }

  func testLoweredCapDropsImpossibleItemBeforeOlderHistory() {
    let huge = image(bytes: 101)
    let old = image(bytes: 10)
    let meter = StorageMeter(imageStore: nil)
    XCTAssertEqual(meter.itemsToEvict(history: [huge, old], favorites: [], capBytes: 100), [huge.id])
    let favorite = image(bytes: 40, isFavorite: true)
    let oversizedItem = image(bytes: 70)
    XCTAssertEqual(
      meter.itemsToEvict(
        history: [oversizedItem, old],
        favorites: [favorite], capBytes: 100), [oversizedItem.id])
  }

  func testNothingIsEvictedAtTheCap() {
    let history = [image(bytes: 100), image(bytes: 100)]
    XCTAssertEqual(StorageMeter().itemsToEvict(history: history, favorites: [], capBytes: 200), [])
  }

  func testOldestGoFirstAndOnlyAsManyAsNeeded() {
    let history = (0..<4).map { _ in image(bytes: 100) }
    let evicted = StorageMeter().itemsToEvict(history: history, favorites: [], capBytes: 250)
    XCTAssertEqual(evicted, [history[2].id, history[3].id])
  }

  func testFavoritesAreKeptEvenOverTheCap() {
    let favorite = image(bytes: 500, isFavorite: true)
    let recent = image(bytes: 100)
    let evicted = StorageMeter().itemsToEvict(
      history: [recent, favorite], favorites: [favorite], capBytes: 50
    )
    XCTAssertEqual(evicted, [recent.id])
  }

  func testFavoritedImageCountsOnce() {
    let favorite = image(bytes: 100, isFavorite: true)
    let recent = image(bytes: 10)
    let evicted = StorageMeter().itemsToEvict(
      history: [recent, favorite], favorites: [favorite], capBytes: 110
    )
    XCTAssertEqual(evicted, [])
  }

  func testFavoritedTextCountsInBothLists() throws {
    let favorite = ClipboardItem(content: "hello", timestamp: Date(), isFavorite: true)
    let recent = image(bytes: 10)
    let textBytes = Int64(try JSONEncoder().encode(favorite).count)
    let meter = StorageMeter()

    XCTAssertEqual(
      meter.itemsToEvict(history: [recent, favorite], favorites: [favorite], capBytes: textBytes * 2 + 10), []
    )
    XCTAssertEqual(
      meter.itemsToEvict(history: [recent, favorite], favorites: [favorite], capBytes: textBytes + 10),
      [recent.id]
    )
  }

  func testBreakdownTracksMetadataChangesWithWarmCache() throws {
    let meter = StorageMeter(imageStore: nil)
    var text = ClipboardItem(content: "hello", timestamp: .now)
    _ = meter.itemsToEvict(history: [text], favorites: [], capBytes: 1_000)
    text.isFavorite = true
    text.isGeneratedPassword = false
    let breakdown = meter.breakdown(history: [text], favorites: [text])
    XCTAssertEqual(breakdown.textBytes, Int64(try JSONEncoder().encode(text).count))
    XCTAssertEqual(breakdown.favoritesBytes, Int64(try JSONEncoder().encode([text]).count))
  }

  func testMeasuringAgainAfterRemovalUsesOnlyWhatIsLeft() {
    let meter = StorageMeter()
    let history = [image(bytes: 100), image(bytes: 100), image(bytes: 100)]
    XCTAssertEqual(meter.itemsToEvict(history: history, favorites: [], capBytes: 200), [history[2].id])
    XCTAssertEqual(
      meter.itemsToEvict(history: Array(history.prefix(2)), favorites: [], capBytes: 200), []
    )
  }

  func testBreakdownCountsFavoritedInlineImageOnce() {
    let favorite = image(bytes: 100, isFavorite: true)
    let breakdown = StorageMeter(imageStore: nil).breakdown(history: [favorite], favorites: [favorite])
    XCTAssertEqual(breakdown.imagesBytes, 100)
    XCTAssertEqual(breakdown.imagesCount, 1)
  }
}
