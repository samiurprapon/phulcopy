/*
 ClipboardImageSweepTests.swift
 PhulcopyTests

 Orphan images (deleted before debounce, immediately evicted, or after a failed
 save) must be swept from disk, and Private Mode must never write images to disk.
*/

import AppKit
import XCTest

@testable import Phulcopy

@MainActor
final class ClipboardImageSweepTests: XCTestCase {
  private var rootDir: URL!
  private var historyDir: URL!
  private var imagesDir: URL!
  private var pasteboard: NSPasteboard!
  private var suiteName: String!
  private var legacyDefaults: UserDefaults!
  private var savedPrivateMode: Any?
  private var savedMaxStorageMB: Any?

  override func setUp() async throws {
    try await super.setUp()
    rootDir = FileManager.default.temporaryDirectory.appendingPathComponent(
      "ClipboardImageSweepTests-\(UUID().uuidString)")
    historyDir = rootDir.appendingPathComponent("History", isDirectory: true)
    imagesDir = rootDir.appendingPathComponent("Images", isDirectory: true)
    pasteboard = NSPasteboard.withUniqueName()
    suiteName = "ClipboardImageSweepTests.\(UUID().uuidString)"
    legacyDefaults = UserDefaults(suiteName: suiteName)

    savedPrivateMode = UserDefaults.standard.object(forKey: AppConstants.UserDefaultsKeys.privateMode)
    savedMaxStorageMB = UserDefaults.standard.object(forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    UserDefaults.standard.set(false, forKey: AppConstants.UserDefaultsKeys.privateMode)
    UserDefaults.standard.set(100, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
  }

  override func tearDown() async throws {
    if let savedPrivateMode {
      UserDefaults.standard.set(savedPrivateMode, forKey: AppConstants.UserDefaultsKeys.privateMode)
    } else {
      UserDefaults.standard.removeObject(forKey: AppConstants.UserDefaultsKeys.privateMode)
    }
    if let savedMaxStorageMB {
      UserDefaults.standard.set(savedMaxStorageMB, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    } else {
      UserDefaults.standard.removeObject(forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    }
    pasteboard.releaseGlobally()
    legacyDefaults.removePersistentDomain(forName: suiteName)
    try? FileManager.default.removeItem(at: rootDir)
    try await super.tearDown()
  }

  private func makePNG() throws -> Data {
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 20, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
  }

  private func imageFiles() -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: imagesDir.path)) ?? []
  }

  private func makeManager() -> ClipboardManager {
    let store = ClipboardHistoryStore(directory: historyDir, legacyDefaults: legacyDefaults)
    let imageStore = ClipboardImageStore(directory: imagesDir)
    return ClipboardManager(store: store, imageStore: imageStore, pasteboard: pasteboard, isInert: false)
  }

  func testQuicklyDeletedImageIsSweptFromDisk() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    // Establish baseline sweep with empty image set.
    manager.flushPersist()
    XCTAssertEqual(imageFiles(), [])

    // Copy an image, then delete it before the 1s persist debounce fires.
    let png = try makePNG()
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    manager.pollNow()
    XCTAssertEqual(manager.clipboardItems.count, 1)

    // The image file may still be being written; the flush must wait for it, then sweep it.
    manager.deleteItem(manager.clipboardItems[0])
    manager.flushPersist()

    XCTAssertEqual(imageFiles(), [], "Orphan image deleted before debounce must be removed from disk")
  }

  func testImageEvictedImmediatelyOnInsertIsSweptFromDisk() throws {
    UserDefaults.standard.set(0, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    manager.flushPersist()

    let png = try makePNG()
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    manager.pollNow()
    XCTAssertTrue(manager.clipboardItems.isEmpty, "Zero-MB cap should evict the new image immediately")

    manager.flushPersist()
    XCTAssertEqual(imageFiles(), [], "Immediately-evicted image file must be swept from disk")
  }

  func testImageDeletedWhileItsFileIsWrittenLeavesNoOrphan() async throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }
    manager.flushPersist()

    pasteboard.clearContents()
    pasteboard.setData(try makePNG(), forType: .png)
    manager.pollNow()
    manager.deleteItem(manager.clipboardItems[0])

    // No flush: the background write and the debounced save must clean up on their own.
    try await Task.sleep(for: .milliseconds(300))
    for _ in 0..<40 where !imageFiles().isEmpty {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(imageFiles(), [])
    XCTAssertTrue(manager.clipboardItems.isEmpty)
  }

  func testFailedSaveRetriesImageSweepOnNextSave() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    let png = try makePNG()
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    manager.pollNow()
    manager.flushPersist()
    XCTAssertEqual(imageFiles().count, 1)

    manager.deleteItem(manager.clipboardItems[0])

    // Make history directory unwritable so saving fails.
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: historyDir.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: historyDir.path) }
    manager.flushPersist()
    XCTAssertEqual(imageFiles().count, 1, "Sweep must not run when save fails")

    // Restore permissions and save again — sweep must now retry and clean up.
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: historyDir.path)
    manager.flushPersist()
    XCTAssertEqual(imageFiles(), [], "Sweep must retry after an earlier failed save")
  }

  func testPrivateModeDoesNotWriteImageToDiskOnPoll() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    // Flip UserDefaults directly without posting privateModeChanged yet.
    UserDefaults.standard.set(true, forKey: AppConstants.UserDefaultsKeys.privateMode)
    let png = try makePNG()
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    manager.pollNow()

    XCTAssertTrue(manager.clipboardItems.isEmpty)
    XCTAssertEqual(imageFiles(), [], "Private Mode must never write image files to disk")
  }

  func testApplyStorageLimitUpdatesStorageBreakdownImmediately() throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    let png = try makePNG()
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    manager.pollNow()
    manager.flushPersist()
    XCTAssertGreaterThan(manager.storageBreakdown().imagesBytes, 0)

    let revisionBefore = manager.storageRevision
    UserDefaults.standard.set(0, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)
    manager.applyStorageLimit()

    XCTAssertEqual(
      manager.storageBreakdown().imagesBytes, 0, "Storage breakdown must reflect evicted images immediately")
    XCTAssertGreaterThan(manager.storageRevision, revisionBefore)
  }

  func testDebouncedSweepBumpsStorageRevision() async throws {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    let png = try makePNG()
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    manager.pollNow()
    manager.flushPersist()

    let revisionBefore = manager.storageRevision
    manager.deleteItem(manager.clipboardItems[0])

    for _ in 0..<40 where manager.storageRevision == revisionBefore {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertGreaterThan(manager.storageRevision, revisionBefore)
    XCTAssertEqual(manager.storageBreakdown().imagesBytes, 0)
  }

  func testCopyGeneratedPasswordMarksPasteboardConcealed() {
    let manager = makeManager()
    defer { manager.stopMonitoring() }

    manager.copyGeneratedPassword("S3cur3!Pass#99")

    XCTAssertEqual(pasteboard.string(forType: .string), "S3cur3!Pass#99")
    XCTAssertTrue(pasteboard.types?.contains(.concealed) == true)
    XCTAssertNil(PasteboardReader.read(from: pasteboard))
    XCTAssertEqual(manager.favoriteItems.first?.content, "S3cur3!Pass#99")
  }

  func testImageStoreUsesOwnerOnlyPermissions() throws {
    let imageStore = ClipboardImageStore(directory: imagesDir)
    let png = try makePNG()
    let fileName = try XCTUnwrap(imageStore.write(png))

    let dirAttrs = try FileManager.default.attributesOfItem(atPath: imagesDir.path)
    let fileAttrs = try FileManager.default.attributesOfItem(atPath: imageStore.url(fileName: fileName).path)
    XCTAssertEqual((dirAttrs[.posixPermissions] as? NSNumber)?.intValue, 0o700)
    XCTAssertEqual((fileAttrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
  }
}
