/*
 ClipboardHistoryStoreTests.swift
 PhulcopyTests

 Covers history persistence, migration from UserDefaults and damaged-data handling.
*/

import SwiftUI
import XCTest

@testable import Phulcopy

final class ClipboardHistoryStoreTests: XCTestCase {
  private var directory: URL!
  private var defaults: UserDefaults!
  private var suiteName: String!
  private var store: ClipboardHistoryStore!

  override func setUp() {
    super.setUp()
    directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    suiteName = "ClipboardHistoryStoreTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
    store = ClipboardHistoryStore(directory: directory, legacyDefaults: defaults)
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
    try? FileManager.default.removeItem(at: directory)
    super.tearDown()
  }

  func testRecopyPersistsTimestampWhenOrderReturnsToOriginal() {
    let original = item("A")
    let other = item("B")
    XCTAssertTrue(store.save([original, other], as: .clipboard))
    var newer = ClipboardItem(content: "A", timestamp: original.timestamp.addingTimeInterval(30))
    newer.id = original.id
    XCTAssertTrue(store.save([newer, other], as: .clipboard))
    guard case .loaded(let saved) = store.load(.clipboard) else { return XCTFail("Missing history") }
    XCTAssertEqual(saved.first?.timestamp, newer.timestamp)
  }

  private func item(_ content: String) -> ClipboardItem {
    ClipboardItem(content: content, timestamp: Date())
  }

  private func setLegacy(_ items: [ClipboardItem], for list: ClipboardHistoryStore.List) throws {
    defaults.set(try JSONEncoder().encode(items), forKey: list.legacyKey)
  }

  private func loadedContents(_ list: ClipboardHistoryStore.List) -> [String]? {
    guard case .loaded(let items) = store.load(list) else { return nil }
    return items.map(\.content)
  }

  func testHostAppIsInertDuringTests() {
    XCTAssertTrue(TestEnvironment.isActive)
  }

  func testMissingWhenNothingStored() {
    guard case .missing = store.load(.clipboard) else { return XCTFail("expected missing") }
  }

  func testSaveAndLoadKeepsListsSeparate() {
    XCTAssertTrue(store.save([item("a"), item("b")], as: .clipboard))
    XCTAssertTrue(store.save([item("fav")], as: .favorites))
    XCTAssertEqual(loadedContents(.clipboard), ["a", "b"])
    XCTAssertEqual(loadedContents(.favorites), ["fav"])
  }

  func testSavedFileIsOwnerOnly() throws {
    store.save([item("secret")], as: .favorites)
    let attributes = try FileManager.default.attributesOfItem(atPath: store.fileURL(for: .favorites).path)
    XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
  }

  func testLargeSaveRoundTripsAcrossChunks() {
    let contents = (0..<8).map { "\($0) \"quoted\" é, ] [" + String(repeating: "x", count: 100_000) }
    XCTAssertTrue(store.save(contents.map(item), as: .clipboard))
    XCTAssertEqual(loadedContents(.clipboard), contents)
  }

  func testLargeHistorySupportsRepeatedPrependTrimAndEdits() throws {
    let large = item(String(repeating: "x", count: 1_000_000))
    let first = item("first")
    let second = item("second")
    XCTAssertTrue(store.save([large, first, second], as: .clipboard))
    XCTAssertTrue(store.save([item("a"), large, first], as: .clipboard))
    XCTAssertEqual(loadedContents(.clipboard), ["a", large.content, "first"])
    guard case .loaded(var saved) = store.load(.clipboard) else { return XCTFail("expected list") }
    saved.insert(contentsOf: [item("b"), item("c")], at: 0)
    XCTAssertTrue(store.save(saved, as: .clipboard))
    XCTAssertEqual(loadedContents(.clipboard), saved.map(\.content))
    saved[2].isFavorite = true
    XCTAssertTrue(store.save(saved, as: .clipboard))
    guard case .loaded(let changed) = store.load(.clipboard) else { return XCTFail("expected edit") }
    XCTAssertTrue(changed[2].isFavorite)
    XCTAssertTrue(store.save([], as: .clipboard))
    XCTAssertEqual(loadedContents(.clipboard), [])
  }

  func testEmptyListReplacesPreviousSave() {
    store.save([item("old")], as: .clipboard)
    XCTAssertTrue(store.save([], as: .clipboard))
    XCTAssertEqual(loadedContents(.clipboard), [])
  }

  func testFailedSaveKeepsPreviousFileAndLeavesNoTemporary() throws {
    store.save([item("old")], as: .clipboard)
    // JSON has no infinity, so encoding this date fails partway through.
    let broken = ClipboardItem(content: "bad", timestamp: Date(timeIntervalSinceReferenceDate: .infinity))
    XCTAssertFalse(store.save([item("new"), broken], as: .clipboard))
    XCTAssertEqual(loadedContents(.clipboard), ["old"])
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["clipboard.json"])
  }

  func testSaveRemovesOnlyStaleTemporaryFiles() throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let stale = directory.appendingPathComponent("clipboard-stale.tmp")
    let fresh = directory.appendingPathComponent("clipboard-fresh.tmp")
    try Data().write(to: stale)
    try Data().write(to: fresh)
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSinceNow: -7200)], ofItemAtPath: stale.path)
    XCTAssertTrue(store.save([item("a")], as: .clipboard))
    XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path))
  }

  func testMigrationMovesLegacyDataToFile() throws {
    try setLegacy([item("old")], for: .clipboard)
    XCTAssertEqual(loadedContents(.clipboard), ["old"])
    XCTAssertNil(defaults.data(forKey: "clipboardItems"))
    XCTAssertEqual(loadedContents(.clipboard), ["old"])
  }

  func testLegacyDataSurvivesFailedMigration() throws {
    // A file where the directory should be makes every write fail.
    try Data().write(to: directory)
    try setLegacy([item("old")], for: .clipboard)
    XCTAssertEqual(loadedContents(.clipboard), ["old"])
    XCTAssertNotNil(defaults.data(forKey: "clipboardItems"))
  }

  func testReappearedLegacyDataIsMergedOnce() throws {
    let shared = item("shared")
    store.save([shared], as: .clipboard)
    try setLegacy([item("newer"), shared], for: .clipboard)
    XCTAssertEqual(loadedContents(.clipboard), ["newer", "shared"])
    XCTAssertNil(defaults.data(forKey: "clipboardItems"))
  }

  func testUnreadableFileIsSetAside() throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data("broken".utf8).write(to: store.fileURL(for: .clipboard))
    guard case .unreadable = store.load(.clipboard) else { return XCTFail("expected unreadable") }

    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    XCTAssertEqual(files.count, 1)
    XCTAssertEqual(try Data(contentsOf: files[0]), Data("broken".utf8))
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL(for: .clipboard).path))
  }

  func testUnreadableLegacyDataIsKept() {
    defaults.set(Data("broken".utf8), forKey: "clipboardItems")
    guard case .unreadable = store.load(.clipboard) else { return XCTFail("expected unreadable") }
    XCTAssertNotNil(defaults.data(forKey: "clipboardItems"))
  }

  func testSweepKeepsReferencedAndNewerImages() throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent("image.png")
    try Data([1]).write(to: url)
    let later = Date().addingTimeInterval(60)
    let earlier = Date().addingTimeInterval(-60)

    XCTAssertTrue(ClipboardImageStore.isOrphan(url, referenced: [], cutoff: later))
    XCTAssertFalse(ClipboardImageStore.isOrphan(url, referenced: ["image.png"], cutoff: later))
    XCTAssertFalse(ClipboardImageStore.isOrphan(url, referenced: [], cutoff: earlier))
  }

  func testExplicitDesignIgnoresCustomFamily() {
    func font(_ family: String, design: Font.Design?) -> Font {
      AppFont.resolved(
        baseSize: 19, family: family, manualSize: AppConstants.UI.defaultFontSize,
        autoScale: false, popoverWidth: 440, popoverHeight: 520,
        design: design, weight: nil
      )
    }
    let system = AppConstants.UI.systemFontFamily
    XCTAssertEqual(font("Times New Roman", design: .monospaced), font(system, design: .monospaced))
    XCTAssertNotEqual(font("Times New Roman", design: nil), font(system, design: nil))
  }
}
