/*
 ClipboardManagerBehaviorTests.swift
 PhulcopyTests

 Covers Favorites ordering, immediate limit enforcement, missing-image copy
 safety, and legacy inline-image migration deduplication.
*/

import AppKit
import XCTest

@testable import Phulcopy

@MainActor
final class ClipboardManagerBehaviorTests: XCTestCase {
  private var rootDir: URL!
  private var historyDir: URL!
  private var imagesDir: URL!
  private var pasteboard: NSPasteboard!
  private var suiteName: String!
  private var legacyDefaults: UserDefaults!
  private var savedPrivateMode: Any?
  private var savedMaxStorageMB: Any?
  private var savedHistoryLimit: Any?

  override func setUp() async throws {
    try await super.setUp()
    rootDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("ClipboardManagerBehaviorTests-\(UUID().uuidString)")
    historyDir = rootDir.appendingPathComponent("History", isDirectory: true)
    imagesDir = rootDir.appendingPathComponent("Images", isDirectory: true)
    pasteboard = NSPasteboard.withUniqueName()
    suiteName = "ClipboardManagerBehaviorTests.\(UUID().uuidString)"
    legacyDefaults = UserDefaults(suiteName: suiteName)

    savedPrivateMode = UserDefaults.standard.object(forKey: AppConstants.UserDefaultsKeys.privateMode)
    savedMaxStorageMB = UserDefaults.standard.object(forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    savedHistoryLimit = UserDefaults.standard.object(forKey: AppConstants.UserDefaultsKeys.rememberClippings)
    UserDefaults.standard.set(false, forKey: AppConstants.UserDefaultsKeys.privateMode)
    UserDefaults.standard.set(100, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    UserDefaults.standard.set(256, forKey: AppConstants.UserDefaultsKeys.rememberClippings)
  }

  override func tearDown() async throws {
    restoreDefault(savedPrivateMode, forKey: AppConstants.UserDefaultsKeys.privateMode)
    restoreDefault(savedMaxStorageMB, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    restoreDefault(savedHistoryLimit, forKey: AppConstants.UserDefaultsKeys.rememberClippings)
    pasteboard.releaseGlobally()
    legacyDefaults.removePersistentDomain(forName: suiteName)
    try? FileManager.default.removeItem(at: rootDir)
    try await super.tearDown()
  }

  private func restoreDefault(_ value: Any?, forKey key: String) {
    if let value {
      UserDefaults.standard.set(value, forKey: key)
    } else {
      UserDefaults.standard.removeObject(forKey: key)
    }
  }

  private func makeManager() -> ClipboardManager {
    let store = ClipboardHistoryStore(directory: historyDir, legacyDefaults: legacyDefaults)
    let imageStore = ClipboardImageStore(directory: imagesDir)
    return ClipboardManager(store: store, imageStore: imageStore, pasteboard: pasteboard, isInert: false)
  }

  private func copyText(_ text: String, into manager: ClipboardManager) {
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
    manager.pollNow()
  }

  private func makePNG() throws -> Data {
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
  }

  func testStartupCapturesExistingPasteboardOnceAndFollowsNewCopies() {
    pasteboard.clearContents()
    pasteboard.setString("existing", forType: .string)
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    manager.pollNow()
    manager.pollNow()
    XCTAssertEqual(manager.clipboardItems.map(\.content), ["existing"])
    copyText("later", into: manager)
    XCTAssertEqual(manager.clipboardItems.map(\.content), ["later", "existing"])
  }

  func testRestartSkipsOnlyTheUnchangedPrivateCopy() {
    let monitor = PasteboardMonitor(pasteboard: pasteboard)
    monitor.privateModeDidChange(enabled: true)
    pasteboard.clearContents()
    pasteboard.setString("private", forType: .string)
    monitor.privateModeDidChange(enabled: false)
    monitor.stop()

    let first = makeManager()
    first.pollNow()
    first.stopMonitoring()
    XCTAssertTrue(first.clipboardItems.isEmpty)

    pasteboard.clearContents()
    pasteboard.setString("while closed", forType: .string)
    let second = makeManager()
    defer { second.stopMonitoring() }
    second.pollNow()
    XCTAssertEqual(second.clipboardItems.map(\.content), ["while closed"])
  }

  func testPasswordRemainsConcealedWhenCopiedFromSavedFavorites() throws {
    let first = makeManager()
    first.copyGeneratedPassword("synthetic")
    first.stopMonitoring()
    first.flushPersist()
    let second = makeManager()
    defer { second.stopMonitoring() }
    second.copyToClipboard(try XCTUnwrap(second.favoriteItems.first))
    XCTAssertEqual(pasteboard.string(forType: .string), "synthetic")
    XCTAssertNil(PasteboardReader.read(from: pasteboard))
  }

  func testOversizedCopyPreservesHistoryEvenAtCountLimit() {
    UserDefaults.standard.set(1, forKey: AppConstants.UserDefaultsKeys.rememberClippings)
    UserDefaults.standard.set(1, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    copyText("keep", into: manager)
    copyText(String(repeating: "A", count: 1_000_001), into: manager)
    XCTAssertEqual(manager.clipboardItems.map(\.content), ["keep"])
  }

  func testQuarantinedHistoryStillProtectsImagesAfterSecondRestart() throws {
    let store = ClipboardHistoryStore(directory: historyDir, legacyDefaults: legacyDefaults)
    let images = ClipboardImageStore(directory: imagesDir)
    let name = try XCTUnwrap(images.write(makePNG()))
    let image = ClipboardItem(content: "image", timestamp: .now, imageFileName: name)
    XCTAssertTrue(store.save([image], as: .clipboard))
    let file = store.fileURL(for: .clipboard)
    try Data(contentsOf: file).dropLast().write(to: file)
    for _ in 0..<2 {
      let manager = makeManager()
      manager.stopMonitoring()
      manager.flushPersist()
      XCTAssertNotNil(images.read(fileName: name))
    }
  }

  func testHistoryOnlyChangeLeavesSavedFavoritesUntouched() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    manager.copyGeneratedPassword("synthetic")
    manager.flushPersist()
    let file = historyDir.appendingPathComponent("favorites.json")
    let original = try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? NSNumber
    XCTAssertNotNil(original)
    copyText("new", into: manager)
    manager.flushPersist()
    XCTAssertEqual(
      try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? NSNumber, original)
  }

  func testDeferredStartupProtectsHistoryAndCapturesCopyDuringLoad() async throws {
    let store = ClipboardHistoryStore(directory: historyDir, legacyDefaults: legacyDefaults)
    let old = ClipboardItem(content: "saved", timestamp: .now)
    XCTAssertTrue(store.save([old], as: .clipboard))
    let manager = ClipboardManager(
      store: store, imageStore: ClipboardImageStore(directory: imagesDir),
      pasteboard: pasteboard, deferLoading: true)
    defer { manager.stopMonitoring() }
    manager.flushPersist()
    pasteboard.clearContents()
    pasteboard.setString("new", forType: .string)
    await manager.startLoading()
    manager.pollNow()
    XCTAssertEqual(manager.clipboardItems.map(\.content), ["new", "saved"])
  }

  func testStarringInsertsAtTopOfFavorites() {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    copyText("first", into: manager)
    copyText("second", into: manager)
    let first = manager.clipboardItems[1]
    let second = manager.clipboardItems[0]

    manager.toggleFavorite(first)
    manager.toggleFavorite(second)

    XCTAssertEqual(manager.favoriteItems.map(\.content), ["second", "first"])
  }

  func testUnfavoritingEnforcesStorageLimitImmediately() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    let png = try makePNG()
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    manager.pollNow()
    let item = try XCTUnwrap(manager.clipboardItems.first)
    manager.toggleFavorite(item)

    // Lower cap to 0 MB: item stays because it is favorited.
    UserDefaults.standard.set(0, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    manager.applyStorageLimit()
    XCTAssertEqual(manager.clipboardItems.count, 1)

    // Un-favoriting should immediately evict it instead of waiting for the next copy.
    manager.toggleFavorite(manager.clipboardItems[0])
    XCTAssertTrue(manager.clipboardItems.isEmpty)
    XCTAssertTrue(manager.favoriteItems.isEmpty)
  }

  func testApplyHistoryLimitTrimsExistingItemsImmediately() {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    for i in 1...5 {
      copyText("item-\(i)", into: manager)
    }
    XCTAssertEqual(manager.clipboardItems.count, 5)

    UserDefaults.standard.set(2, forKey: AppConstants.UserDefaultsKeys.rememberClippings)
    manager.applyHistoryLimit()

    XCTAssertEqual(manager.clipboardItems.map(\.content), ["item-5", "item-4"])
  }

  private func copyImage(_ png: Data, into manager: ClipboardManager) {
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    manager.pollNow()
  }

  func testCopiedImageIsUsableBeforeItsFileIsWritten() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    let png = try makePNG()
    copyImage(png, into: manager)
    copyText("after", into: manager)

    // The main thread hasn't yielded, so the file can't have replaced the inline bytes yet.
    let item = try XCTUnwrap(manager.clipboardItems.last)
    XCTAssertEqual(manager.clipboardItems.count, 2)
    XCTAssertEqual(item.imageData, png)
    XCTAssertNil(item.imageFileName)
    XCTAssertTrue(manager.copyToClipboard(item))
    XCTAssertEqual(pasteboard.data(forType: .png), png)
  }

  func testImageMovesToAFileInHistoryAndFavorites() async throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    let png = try makePNG()
    copyImage(png, into: manager)
    manager.toggleFavorite(manager.clipboardItems[0])

    for _ in 0..<40 where manager.clipboardItems[0].imageFileName == nil {
      try await Task.sleep(for: .milliseconds(50))
    }
    let fileName = try XCTUnwrap(manager.clipboardItems[0].imageFileName)
    XCTAssertNil(manager.clipboardItems[0].imageData)
    XCTAssertEqual(manager.favoriteItems[0].imageFileName, fileName)
    XCTAssertNil(manager.favoriteItems[0].imageData)
    XCTAssertEqual(try Data(contentsOf: imagesDir.appendingPathComponent(fileName)), png)
  }

  func testQuitRightAfterCopyingAnImageSavesItAsAFile() throws {
    let png = try makePNG()
    let first = makeManager()
    copyImage(png, into: first)
    first.stopMonitoring()
    first.flushPersist()

    pasteboard.clearContents()
    let second = makeManager()
    defer { second.stopMonitoring() }
    let item = try XCTUnwrap(second.clipboardItems.first)
    XCTAssertNotNil(item.imageFileName)
    XCTAssertEqual(second.imageDataPayload(for: item), png)
  }

  func testSameImageCopiedTwiceIsKeptOnce() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    let png = try makePNG()
    copyImage(png, into: manager)
    copyImage(png, into: manager)
    XCTAssertEqual(manager.clipboardItems.count, 1, "Compared with the inline bytes")

    manager.flushPersist()
    copyImage(png, into: manager)
    XCTAssertEqual(manager.clipboardItems.count, 1, "Compared with the saved file")
  }

  // MARK: - Duplicates

  func testCopyingAnOlderTextAgainMovesItToTheTop() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    copyText("A", into: manager)
    let original = try XCTUnwrap(manager.clipboardItems.first)
    copyText("B", into: manager)
    copyText("A", into: manager)
    XCTAssertEqual(manager.clipboardItems.map(\.content), ["A", "B"])
    XCTAssertEqual(manager.clipboardItems[0].id, original.id)
    XCTAssertGreaterThan(manager.clipboardItems[0].timestamp, original.timestamp)
  }

  func testTextsThatDifferOnlyInCaseOrSpacesAreBothKept() {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    copyText("abc", into: manager)
    copyText("ABC", into: manager)
    copyText("abc ", into: manager)
    XCTAssertEqual(manager.clipboardItems.map(\.content), ["abc ", "ABC", "abc"])
  }

  func testCopyingAnOlderImageAgainKeepsOneRowAndOneFile() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    let png = try makePNG()
    copyImage(png, into: manager)
    copyText("between", into: manager)
    copyImage(png, into: manager)
    XCTAssertEqual(manager.clipboardItems.map(\.isImageItem), [true, false], "Compared with the inline bytes")

    manager.flushPersist()
    copyText("between", into: manager)
    copyImage(png, into: manager)
    manager.flushPersist()
    XCTAssertEqual(manager.clipboardItems.map(\.isImageItem), [true, false], "Compared with the saved file")
    XCTAssertEqual(manager.imageDataPayload(for: manager.clipboardItems[0]), png)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: imagesDir.path).count, 1)
  }

  func testCopyingOlderFilesAgainMovesThemToTheTop() {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    let file = rootDir.appendingPathComponent("a.txt")
    func copyFile() {
      pasteboard.clearContents()
      pasteboard.writeObjects([file as NSURL])
      manager.pollNow()
    }
    copyFile()
    copyText("between", into: manager)
    copyFile()
    XCTAssertEqual(manager.clipboardItems.map { $0.filePaths != nil }, [true, false])
  }

  func testCopyingAStarredTextAgainKeepsItsStar() {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    copyText("A", into: manager)
    manager.toggleFavorite(manager.clipboardItems[0])
    copyText("B", into: manager)
    copyText("A", into: manager)
    XCTAssertEqual(manager.clipboardItems.map(\.isFavorite), [true, false])

    manager.toggleFavorite(manager.clipboardItems[0])
    XCTAssertTrue(manager.favoriteItems.isEmpty, "The moved row must still control its favorite")
  }

  func testStarringAValueAlreadyInFavoritesKeepsItOnce() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    copyText("A", into: manager)
    manager.toggleFavorite(manager.clipboardItems[0])
    try copyImage(makePNG(), into: manager)
    manager.toggleFavorite(manager.clipboardItems[0])
    manager.clearClipboard()

    copyText("A", into: manager)
    manager.toggleFavorite(manager.clipboardItems[0])
    try copyImage(makePNG(), into: manager)
    manager.toggleFavorite(manager.clipboardItems[0])
    XCTAssertEqual(manager.favoriteItems.map(\.id), manager.clipboardItems.map(\.id))
    XCTAssertEqual(manager.favoriteItems.count, 2)
  }

  func testStarringASavedPasswordKeepsItConcealed() {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    manager.copyGeneratedPassword("synthetic")
    copyText("synthetic", into: manager)
    manager.toggleFavorite(manager.clipboardItems[0])
    XCTAssertEqual(manager.favoriteItems.map(\.isGeneratedPassword), [true])
    XCTAssertEqual(manager.clipboardItems.map(\.isGeneratedPassword), [true])
  }

  func testMergingDuplicatesPreservesSensitiveFavoriteEvenAtHead() throws {
    for flag in [true, nil] as [Bool?] {
      let manager = makeManager()
      defer { manager.stopMonitoring() }
      var plain = ClipboardItem(content: "secret", timestamp: .now, isFavorite: true)
      plain.isGeneratedPassword = false
      var sensitive = plain
      sensitive.id = UUID()
      sensitive.isGeneratedPassword = flag
      manager.clipboardItems = [plain, sensitive]
      manager.favoriteItems = [plain, sensitive]
      copyText("secret", into: manager)
      XCTAssertEqual(manager.clipboardItems.map(\.id), [plain.id])
      XCTAssertEqual(manager.favoriteItems.map(\.isGeneratedPassword), [true])
      XCTAssertTrue(manager.copyToClipboard(try XCTUnwrap(manager.clipboardItems.first)))
      XCTAssertTrue(pasteboard.types?.contains(.concealed) == true)
    }
  }

  private func savedImage(_ data: Data) throws -> ClipboardItem {
    var item = ClipboardItem(content: "image", timestamp: .now, imageFileName: ClipboardImageStore.newFileName())
    item.imageDigest = ClipboardItem.digest(data)
    let store = ClipboardHistoryStore(directory: historyDir, legacyDefaults: legacyDefaults)
    XCTAssertTrue(store.save([item], as: .clipboard))
    return item
  }

  func testQuitDuringFailedRepairKeepsGoodBytesInBothLists() throws {
    let png = try makePNG()
    let item = try savedImage(png)
    let images = ClipboardImageStore(directory: imagesDir)
    let name = try XCTUnwrap(item.imageFileName)
    XCTAssertNotNil(images.write(Data([1, 2, 3]), fileName: name))
    // A directory at the temporary path forces the repair to fail before the rename.
    try FileManager.default.createDirectory(
      at: images.url(fileName: name).appendingPathExtension("tmp"), withIntermediateDirectories: true)
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    manager.toggleFavorite(item)
    copyImage(png, into: manager)
    manager.flushPersist()
    let store = ClipboardHistoryStore(directory: historyDir, legacyDefaults: legacyDefaults)
    for list in ClipboardHistoryStore.List.allCases {
      guard case .loaded(let rows) = store.load(list) else { return XCTFail("Missing list") }
      XCTAssertEqual(rows.first?.imageData, png)
      XCTAssertNil(rows.first?.imageFileName)
    }
  }

  func testRestoringMissingImageCountsItsBytesAgainstLimit() throws {
    UserDefaults.standard.set(1, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    var png = try makePNG()
    png.append(Data(count: 600_000))
    let item = try savedImage(png)
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    copyImage(png, into: manager)
    manager.flushPersist()
    XCTAssertEqual(manager.clipboardItems.first?.id, item.id)
    copyText(String(repeating: "a", count: 600_000), into: manager)
    manager.flushPersist()
    XCTAssertEqual(manager.clipboardItems.count, 1)
    XCTAssertFalse(manager.clipboardItems[0].isImageItem)
  }

  func testLargeInvalidImagePreservesTextFallbackInOrder() {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    pasteboard.clearContents()
    pasteboard.setData(Data(count: 300_000), forType: .png)
    pasteboard.setString("fallback", forType: .string)
    manager.pollNow()
    XCTAssertTrue(manager.clipboardItems.isEmpty)
    copyText("later", into: manager)
    manager.flushPersist()
    XCTAssertEqual(manager.clipboardItems.map(\.content), ["later", "fallback"])
  }

  func testLargeImageDoesNotBlockCaptureAndFlushPreservesOrder() throws {
    var png = try makePNG()
    png.append(Data(count: 2_000_000))
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    copyImage(png, into: manager)
    XCTAssertTrue(manager.clipboardItems.isEmpty, "Large images finish indexing on a later main-loop turn")
    copyText("later", into: manager)
    manager.flushPersist()
    XCTAssertEqual(manager.clipboardItems.map(\.isImageItem), [false, true])
    XCTAssertEqual(manager.imageDataPayload(for: try XCTUnwrap(manager.clipboardItems.last)), png)
    copyImage(png, into: manager)
    manager.clearClipboard()
    manager.flushPersist()
    XCTAssertTrue(manager.clipboardItems.isEmpty)
  }

  func testLegacyFileGetsPersistentFingerprintAndStillDeduplicates() throws {
    let png = try makePNG()
    let name = try XCTUnwrap(ClipboardImageStore(directory: imagesDir).write(png))
    let old = ClipboardItem(content: "Image", timestamp: .now, imageFileName: name)
    let store = ClipboardHistoryStore(directory: historyDir, legacyDefaults: legacyDefaults)
    XCTAssertTrue(store.save([old], as: .clipboard))
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    manager.flushPersist()
    guard case .loaded(let items) = store.load(.clipboard) else { return XCTFail("Missing history") }
    XCTAssertEqual(items.first?.imageDigest, ClipboardItem.digest(png))
    copyImage(png, into: manager)
    manager.flushPersist()
    XCTAssertEqual(manager.clipboardItems.map(\.id), [old.id])
    try FileManager.default.removeItem(at: imagesDir.appendingPathComponent(name))
    copyImage(png, into: manager)
    XCTAssertEqual(manager.imageDataPayload(for: try XCTUnwrap(manager.clipboardItems.first)), png)
    manager.flushPersist()
    XCTAssertEqual(manager.clipboardItems.map(\.id), [old.id])
    XCTAssertEqual(manager.imageDataPayload(for: try XCTUnwrap(manager.clipboardItems.first)), png)
  }

  func testDuplicatesSavedByOlderVersionsMergeOnTheNextCopy() {
    let old = [true, false, true].map { ClipboardItem(content: "A", timestamp: .now, isFavorite: $0) }
    let store = ClipboardHistoryStore(directory: historyDir, legacyDefaults: legacyDefaults)
    XCTAssertTrue(store.save([ClipboardItem(content: "B", timestamp: .now)] + old, as: .clipboard))
    XCTAssertTrue(store.save([old[0], old[2]], as: .favorites))
    pasteboard.clearContents()
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    XCTAssertEqual(manager.clipboardItems.count, 4)

    copyText("A", into: manager)
    XCTAssertEqual(manager.clipboardItems.map(\.content), ["A", "B"])
    XCTAssertEqual(manager.favoriteItems.map(\.id), [manager.clipboardItems[0].id])
  }

  func testRestartDoesNotRecordTheAppsOwnLastCopyAgain() {
    let first = makeManager()
    copyText("A", into: first)
    copyText("B", into: first)
    first.copyToClipboard(first.clipboardItems[1])
    first.stopMonitoring()
    first.flushPersist()
    let second = makeManager()
    second.pollNow()
    XCTAssertEqual(second.clipboardItems.map(\.content).sorted(), ["A", "B"])

    second.copyGeneratedPassword("synthetic")
    second.stopMonitoring()
    second.flushPersist()
    let third = makeManager()
    defer { third.stopMonitoring() }
    third.pollNow()
    XCTAssertEqual(third.clipboardItems.map(\.content).sorted(), ["A", "B"])
  }

  func testImageStaysInlineWhenItsFileCannotBeWritten() throws {
    // A file where the folder should be makes every write fail.
    try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
    try Data().write(to: imagesDir)
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    let png = try makePNG()
    copyImage(png, into: manager)
    manager.flushPersist()
    XCTAssertEqual(manager.clipboardItems.first?.imageData, png)
    XCTAssertNil(manager.clipboardItems.first?.imageFileName)
  }

  func testCopyMissingImageDoesNotWriteCaptionAsText() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    let png = try makePNG()
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    manager.pollNow()
    manager.flushPersist()
    let imageItem = try XCTUnwrap(manager.clipboardItems.first)
    let fileName = try XCTUnwrap(imageItem.imageFileName)

    try FileManager.default.removeItem(at: imagesDir.appendingPathComponent(fileName))

    pasteboard.clearContents()
    pasteboard.setString("untouched", forType: .string)
    XCTAssertFalse(manager.copyToClipboard(imageItem))

    XCTAssertEqual(
      pasteboard.string(forType: .string),
      "untouched",
      "Copying an image with a missing file must not copy its caption as text"
    )
  }

  func testMigratingFavoritedInlineImageWritesSingleFileOnDisk() throws {
    let png = try makePNG()
    let legacyImage = ClipboardItem(content: "Image 16 x 16", timestamp: Date(), isFavorite: true, imageData: png)
    let store = ClipboardHistoryStore(directory: historyDir, legacyDefaults: legacyDefaults)
    XCTAssertTrue(store.save([legacyImage], as: .clipboard))
    XCTAssertTrue(store.save([legacyImage], as: .favorites))

    let manager = makeManager()
    defer { manager.stopMonitoring() }

    let files = (try? FileManager.default.contentsOfDirectory(atPath: imagesDir.path)) ?? []
    XCTAssertEqual(files.count, 1, "Migrating a favorited inline image must write one file, not duplicates")
    XCTAssertEqual(manager.clipboardItems.first?.imageFileName, manager.favoriteItems.first?.imageFileName)
    XCTAssertNil(manager.clipboardItems.first?.imageData)
    XCTAssertNil(manager.favoriteItems.first?.imageData)
  }
}
