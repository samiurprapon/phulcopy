/*
 ClipboardManagerTests.swift
 Phulcopy

 Load/decode path, storage accounting and cap eviction, mutations with
 persistence, image payload access, inline-to-disk migration, and generated
 password capture. Runs with an isolated store and snapshot/restored defaults.
*/

import XCTest
@testable import Phulcopy

@MainActor
final class ClipboardManagerTests: StoreIsolatingTestCase {

	// MARK: - Load / init

	func testInitLoadsSeededItemsFavoritesAndActiveId() {
		let items = [textItem("newest"), textItem("oldest")]
		let favorites = [textItem("saved password", favorite: true)]
		seed(items, favorites: favorites, active: items[0].id)

		let manager = makeManager()

		XCTAssertEqual(manager.clipboardItems.map(\.id), items.map(\.id))
		XCTAssertEqual(manager.favoriteItems.map(\.id), favorites.map(\.id))
		XCTAssertEqual(manager.activeItemId, items[0].id)
	}

	func testInitWithCorruptStoredDataStartsEmpty() {
		UserDefaults.standard.set(Data("not json".utf8), forKey: "clipboardItems")
		UserDefaults.standard.set(Data("also not json".utf8), forKey: "favoriteItems")

		let manager = makeManager()

		XCTAssertTrue(manager.clipboardItems.isEmpty)
		XCTAssertTrue(manager.favoriteItems.isEmpty)
	}

	func testInitIgnoresNonUUIDActiveId() {
		UserDefaults.standard.set("garbage", forKey: "activeItemId")
		XCTAssertNil(makeManager().activeItemId)
	}

	// MARK: - Storage accounting

	func testStorageBreakdownCountsByCategory() {
		let fileItem = ClipboardItem(content: "files", timestamp: Date(), filePaths: ["/tmp/a.txt"])
		let imageItem = ClipboardItem(content: "Image 2 x 2", timestamp: Date(), imageData: Data(repeating: 3, count: 128))
		seed(
			[textItem("one"), textItem("two"), fileItem, imageItem],
			favorites: [textItem("favorite text", favorite: true)]
		)
		let manager = makeManager()

		let breakdown = manager.storageBreakdown()
		XCTAssertEqual(breakdown.textCount, 2)
		XCTAssertEqual(breakdown.filesCount, 1)
		XCTAssertEqual(breakdown.imagesCount, 1)
		XCTAssertEqual(breakdown.favoritesCount, 1)
	}

	func testStorageBreakdownTextBytesAreEncodedFootprint() throws {
		let one = textItem("one")
		let two = textItem("two")
		seed([one, two])
		let manager = makeManager()

		let expected = try encoder.encode(one).count + encoder.encode(two).count
		XCTAssertEqual(manager.storageBreakdown().textBytes, Int64(expected))
	}

	func testImageBytesCountDiskAndInlinePayloads() throws {
		let diskPayload = Data(repeating: 5, count: 100)
		let fileName = try XCTUnwrap(ClipboardImageStore.write(diskPayload))
		let inlinePayload = Data(repeating: 6, count: 200)
		let diskItem = ClipboardItem(content: "Image 1 x 1", timestamp: Date(), imageFileName: fileName)
		let inlineItem = ClipboardItem(content: "Image 2 x 2", timestamp: Date(), imageData: inlinePayload)
		seed([diskItem, inlineItem])
		let manager = makeManager()

		// Inline migrates to a second file at init; disk + inline = 300 total
		// (isolated store started empty). breakdown.imagesBytes routes
		// through usedImageStorageBytes, so one assertion covers both.
		XCTAssertEqual(manager.storageBreakdown().imagesBytes, 300)
		XCTAssertEqual(manager.usedImageStorageBytes(), 300)
	}

	func testApplyStorageLimitNoOpWhenUnderCap() {
		seed([textItem("one"), textItem("two"), textItem("three")])
		let manager = makeManager()

		manager.applyStorageLimit()

		XCTAssertEqual(manager.clipboardItems.count, 3)
	}

	// MARK: - Cap eviction (driven through init — enforceStorageLimit is private)

	func testEvictionRemovesOldestFirst() throws {
		// ~1.2 MB per item: with a 3 MB cap, exactly the oldest of three
		// crosses the line, so the eviction window is deterministic.
		let big = String(repeating: "a", count: 1_200_000)
		let oldest = ClipboardItem(content: big + "-old", timestamp: Date())
		let middle = ClipboardItem(content: big + "-mid", timestamp: Date())
		let newest = ClipboardItem(content: big + "-new", timestamp: Date())
		UserDefaults.standard.set(3, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
		seed([newest, middle, oldest])

		let manager = makeManager()

		XCTAssertEqual(manager.clipboardItems.map(\.content), [newest.content, middle.content])
		let saved = try savedClipboardItems()
		XCTAssertEqual(saved.map(\.content), [newest.content, middle.content])
	}

	func testEvictionProtectsFavorites() {
		UserDefaults.standard.set(0, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
		let favorite = textItem("keep me", favorite: true)
		seed([textItem("plain newest"), favorite, textItem("plain oldest")], favorites: [favorite])

		let manager = makeManager()

		XCTAssertEqual(manager.clipboardItems.map(\.content), [favorite.content])
		XCTAssertEqual(manager.favoriteItems.map(\.id), [favorite.id])
	}

	func testFavoritesAloneOverCapAreKept() {
		UserDefaults.standard.set(0, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
		let favorite = textItem("over-cap favorite", favorite: true)
		seed([], favorites: [favorite])

		let manager = makeManager()

		XCTAssertEqual(manager.favoriteItems.map(\.id), [favorite.id])
	}

	// MARK: - Mutations + persistence

	func testDeleteItemRemovesFromBothArraysAndClearsActiveId() throws {
		let target = textItem("delete me", favorite: true)
		let other = textItem("keep")
		seed([target, other], favorites: [target], active: target.id)
		let manager = makeManager()

		manager.deleteItem(target)
		manager.flushPersist()

		XCTAssertEqual(manager.clipboardItems.map(\.id), [other.id])
		XCTAssertTrue(manager.favoriteItems.isEmpty)
		XCTAssertNil(manager.activeItemId)
		XCTAssertTrue(try savedFavoriteItems().isEmpty)
	}

	func testDeleteItemSweepsOrphanImageFileFromDisk() throws {
		let payload = Data(repeating: 2, count: 64)
		let fileName = try XCTUnwrap(ClipboardImageStore.write(payload))
		let imageItem = ClipboardItem(content: "Image 1 x 1", timestamp: Date(), imageFileName: fileName)
		seed([imageItem])
		let manager = makeManager()

		manager.deleteItem(imageItem)
		manager.flushPersist()

		XCTAssertNil(ClipboardImageStore.read(fileName: fileName))
	}

	func testToggleFavoriteSyncsBothArrays() throws {
		let target = textItem("star me")
		seed([target])
		let manager = makeManager()

		manager.toggleFavorite(target)
		XCTAssertTrue(manager.clipboardItems[0].isFavorite)
		XCTAssertEqual(manager.favoriteItems.map(\.id), [target.id])

		manager.toggleFavorite(target)
		XCTAssertFalse(manager.clipboardItems[0].isFavorite)
		XCTAssertTrue(manager.favoriteItems.isEmpty)

		manager.flushPersist()
		XCTAssertTrue(try savedFavoriteItems().isEmpty)
	}

	func testToggleFavoriteOnFavoritesOnlyItemRemovesIt() {
		let password = textItem("generated", favorite: true)
		seed([], favorites: [password])
		let manager = makeManager()

		manager.toggleFavorite(password)

		XCTAssertTrue(manager.favoriteItems.isEmpty)
	}

	func testClearClipboardKeepsFavorites() throws {
		let favorite = textItem("saved password", favorite: true)
		seed([textItem("history item")], favorites: [favorite])
		let manager = makeManager()

		manager.clearClipboard()
		manager.flushPersist()

		XCTAssertTrue(manager.clipboardItems.isEmpty)
		XCTAssertEqual(manager.favoriteItems.map(\.id), [favorite.id])
		XCTAssertTrue(try savedClipboardItems().isEmpty)
		XCTAssertEqual(try savedFavoriteItems().map(\.id), [favorite.id])
	}

	func testSetActiveItemPersistsActiveIdSynchronously() throws {
		let target = textItem("activate me")
		seed([target])
		let manager = makeManager()

		manager.setActiveItem(target)

		let stored = try XCTUnwrap(UserDefaults.standard.string(forKey: "activeItemId"))
		XCTAssertEqual(stored, target.id.uuidString)
		XCTAssertEqual(manager.activeItemId, target.id)
	}

	// MARK: - Image payload access

	func testImagePayloadPrefersInlineOverDisk() {
		let inline = Data(repeating: 1, count: 10)
		let item = ClipboardItem(
			content: "Image 1 x 1",
			timestamp: Date(),
			imageData: inline,
			imageFileName: "whatever.png"
		)
		let manager = makeManager()

		XCTAssertEqual(manager.imageDataPayload(for: item), inline)
	}

	func testImagePayloadFallsBackToDiskThenNil() throws {
		let payload = Data(repeating: 4, count: 32)
		let fileName = try XCTUnwrap(ClipboardImageStore.write(payload))
		let diskItem = ClipboardItem(content: "Image 1 x 1", timestamp: Date(), imageFileName: fileName)
		let bogusItem = ClipboardItem(content: "Image 1 x 1", timestamp: Date(), imageFileName: "missing.png")
		let text = textItem("plain text")
		let manager = makeManager()

		XCTAssertEqual(manager.imageDataPayload(for: diskItem), payload)
		XCTAssertNil(manager.imageDataPayload(for: bogusItem))
		XCTAssertNil(manager.imageDataPayload(for: text))
	}

	// MARK: - Inline-to-disk migration

	func testImageMigrationMovesInlineDataToDisk() throws {
		let payload = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
		let inlineItem = ClipboardItem(content: "Image 2 x 2", timestamp: Date(), imageData: payload)
		seed([inlineItem])

		let manager = makeManager()

		let migrated = try XCTUnwrap(manager.clipboardItems.first)
		XCTAssertNil(migrated.imageData)
		let fileName = try XCTUnwrap(migrated.imageFileName)
		XCTAssertTrue(fileName.hasSuffix(".png"))
		XCTAssertEqual(ClipboardImageStore.read(fileName: fileName), payload)

		let saved = try savedClipboardItems()
		XCTAssertNil(saved[0].imageData)
		XCTAssertEqual(saved[0].imageFileName, fileName)
	}

	// MARK: - Generated password capture

	func testCopyGeneratedPasswordSavesToFavoritesOnly() {
		let manager = makeManager()

		manager.copyGeneratedPassword("s3cret-pass")

		XCTAssertTrue(manager.clipboardItems.isEmpty)
		XCTAssertEqual(manager.favoriteItems.count, 1)
		XCTAssertEqual(manager.favoriteItems[0].content, "s3cret-pass")
		XCTAssertTrue(manager.favoriteItems[0].isFavorite)
		XCTAssertEqual(manager.activeItemId, manager.favoriteItems[0].id)
		XCTAssertEqual(NSPasteboard.general.string(forType: .string), "s3cret-pass")
	}

	func testCopyGeneratedPasswordDeduplicatesByContent() {
		let manager = makeManager()

		manager.copyGeneratedPassword("s3cret-pass")
		let firstId = manager.favoriteItems[0].id
		manager.copyGeneratedPassword("s3cret-pass")

		XCTAssertEqual(manager.favoriteItems.count, 1)
		XCTAssertEqual(manager.favoriteItems[0].id, firstId)
		XCTAssertEqual(manager.activeItemId, firstId)
	}

	func testCopyGeneratedPasswordIgnoresWhitespaceOnly() {
		let manager = makeManager()

		manager.copyGeneratedPassword("   ")

		XCTAssertTrue(manager.favoriteItems.isEmpty)
		XCTAssertNil(manager.activeItemId)
	}
}
