/*
 ThumbnailTests.swift
 PhulcopyTests

 Thumbnails must decode once, stay loaded while in use, and be freed afterwards.
*/

import AppKit
import Observation
import XCTest

@testable import Phulcopy

@MainActor
final class ThumbnailTests: XCTestCase {
  private func makeImageItem() throws -> ClipboardItem {
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    return ClipboardItem(content: "Image 300 x 200", timestamp: Date(), imageData: png)
  }

  private func waitUntil(_ condition: () -> Bool) async throws {
    for _ in 0..<100 where !condition() {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertTrue(condition())
  }

  /// Reads every row's image the way the list does, again after each change, and
  /// counts the reads. A reload loop makes the count grow without end.
  @MainActor
  private final class RowReader {
    let manager: ClipboardManager
    var reads = 0

    init(manager: ClipboardManager) { self.manager = manager }

    func read() {
      reads += 1
      withObservationTracking {
        for item in manager.clipboardItems { _ = manager.image(for: item) }
      } onChange: { [weak self] in
        DispatchQueue.main.async { self?.read() }
      }
    }
  }

  func testRowsSettleOnceThumbnailsAreLoaded() async throws {
    let manager = ClipboardManager(isInert: true)
    manager.clipboardItems = try (0..<3).map { _ in try makeImageItem() }
    let reader = RowReader(manager: manager)
    reader.read()

    try await waitUntil { manager.clipboardItems.allSatisfy { manager.image(for: $0) != nil } }
    try await Task.sleep(for: .milliseconds(300))
    let settled = reader.reads
    let images = manager.clipboardItems.map { manager.image(for: $0) }

    try await Task.sleep(for: .milliseconds(500))
    XCTAssertEqual(reader.reads, settled)
    XCTAssertLessThanOrEqual(settled, 4)  // the first read plus one per image
    for (item, image) in zip(manager.clipboardItems, images) {
      XCTAssertTrue(manager.image(for: item) === image)
    }
  }

  func testDeletingAnItemFreesItsThumbnail() async throws {
    let manager = ClipboardManager(isInert: true)
    let kept = try makeImageItem()
    let deleted = try makeImageItem()
    manager.clipboardItems = [kept, deleted]
    try await waitUntil { manager.image(for: kept) != nil && manager.image(for: deleted) != nil }

    weak var keptImage: NSImage?
    weak var deletedImage: NSImage?
    keptImage = manager.image(for: kept)
    deletedImage = manager.image(for: deleted)
    manager.deleteItem(deleted)

    // Cleanup runs with the save, which waits a second.
    try await waitUntil { deletedImage == nil }
    XCTAssertNotNil(keptImage)
  }

  func testFileThumbnailFallsBackToPasteboardPreviewAndPersistsInCache() async throws {
    let cacheDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("ThumbnailTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: cacheDir) }

    let png = try XCTUnwrap(try makeImageItem().imageData)
    let blockedURL = URL(fileURLWithPath: "/nonexistent/sandbox-blocked/photo.png")
    let store = ThumbnailStore(imageStore: nil, fileThumbnailDirectory: cacheDir)

    store.cacheFileThumbnails(urls: [blockedURL], previewData: png)
    try await waitUntil { store.fileThumbnail(for: blockedURL.path) != nil }

    // A fresh store (simulating app relaunch inside App Sandbox) loads the cached thumbnail
    // from inside the container without needing direct read access to the original file.
    let relaunched = ThumbnailStore(imageStore: nil, fileThumbnailDirectory: cacheDir)
    try await waitUntil { relaunched.fileThumbnail(for: blockedURL.path) != nil }

    // Removing the item cleans up the cached thumbnail file on disk.
    relaunched.dropUnused(keeping: [])
    try await waitUntil {
      (try? FileManager.default.contentsOfDirectory(atPath: cacheDir.path)) == []
    }
  }

  func testFileThumbnailIgnoresPasteboardPreviewForNonImageFiles() async throws {
    let cacheDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("ThumbnailTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: cacheDir) }

    let png = try XCTUnwrap(try makeImageItem().imageData)
    let textURL = URL(fileURLWithPath: "/nonexistent/sandbox-blocked/notes.txt")
    let store = ThumbnailStore(imageStore: nil, fileThumbnailDirectory: cacheDir)

    store.cacheFileThumbnails(urls: [textURL], previewData: png)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertNil(store.fileThumbnail(for: textURL.path))
  }

  private func writeSolidPNG(red: CGFloat, blue: CGFloat, to url: URL) throws {
    let color = NSColor(deviceRed: red, green: 0, blue: blue, alpha: 1)
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    for x in 0..<40 {
      for y in 0..<40 { bitmap.setColor(color, atX: x, y: y) }
    }
    try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
  }

  private func centerColor(_ image: NSImage?) -> NSColor? {
    guard let data = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else { return nil }
    return bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.deviceRGB)
  }

  private func isRed(_ image: NSImage?) -> Bool {
    centerColor(image).map { $0.redComponent > 0.8 && $0.blueComponent < 0.3 } ?? false
  }

  private func isBlue(_ image: NSImage?) -> Bool {
    centerColor(image).map { $0.blueComponent > 0.8 && $0.redComponent < 0.3 } ?? false
  }

  func testCopyingAChangedFileAgainRefreshesItsThumbnail() async throws {
    let rootDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("ThumbnailTests-\(UUID().uuidString)", isDirectory: true)
    let cacheDir = rootDir.appendingPathComponent("Cache", isDirectory: true)
    try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: rootDir) }
    let file = rootDir.appendingPathComponent("photo.png")
    let store = ThumbnailStore(imageStore: nil, fileThumbnailDirectory: cacheDir)

    try writeSolidPNG(red: 1, blue: 0, to: file)
    store.cacheFileThumbnails(urls: [file], previewData: nil)
    try await waitUntil { isRed(store.fileThumbnail(for: file.path)) }

    try writeSolidPNG(red: 0, blue: 1, to: file)
    store.cacheFileThumbnails(urls: [file], previewData: nil)
    try await waitUntil { isBlue(store.fileThumbnail(for: file.path)) }

    let relaunched = ThumbnailStore(imageStore: nil, fileThumbnailDirectory: cacheDir)
    try await waitUntil { isBlue(relaunched.fileThumbnail(for: file.path)) }

    // A copy that can't be decoded keeps the last good thumbnail.
    try FileManager.default.removeItem(at: file)
    store.cacheFileThumbnails(urls: [file], previewData: nil)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertTrue(isBlue(store.fileThumbnail(for: file.path)))
  }

  func testInFlightDecodeForDeletedItemIsDiscarded() async throws {
    let store = ThumbnailStore(imageStore: nil, fileThumbnailDirectory: nil)
    let kept = try makeImageItem()
    let deleted = try makeImageItem()

    // Kick off both decodes, then immediately drop `deleted` while decode is in flight.
    store.requestThumbnail(for: kept)
    store.requestThumbnail(for: deleted)
    store.dropUnused(keeping: [kept])

    try await waitUntil { store.hasCachedThumbnail(for: kept.id) }
    try await Task.sleep(for: .milliseconds(150))

    XCTAssertTrue(store.hasCachedThumbnail(for: kept.id))
    XCTAssertFalse(
      store.hasCachedThumbnail(for: deleted.id),
      "In-flight decode for a deleted item must not re-populate thumbnails")
  }
}
