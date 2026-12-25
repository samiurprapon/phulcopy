//
//  ClipboardImageStore.swift
//  Phulcopy
//
//  Stores captured images as files in Application Support/Phulcopy/Images, so
//  the history files hold metadata only.
//
//  Created by Samiur Prapon on 2/9/26.
//

import Foundation

/// Called from the main thread and from background queues.
nonisolated struct ClipboardImageStore: Sendable {
  let directory: URL

  /// Store in Application Support, or `nil` when that folder can't be found.
  static func standard() -> ClipboardImageStore? {
    FileManager.default
      .urls(for: .applicationSupportDirectory, in: .userDomainMask)
      .first
      .map { ClipboardImageStore(directory: $0.appendingPathComponent("Phulcopy/Images", isDirectory: true)) }
  }

  private func ensureDirectory() -> Bool {
    do {
      // Owner-only: screenshots can contain sensitive information.
      try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
      return true
    } catch {
      return false
    }
  }

  /// The extension is always `.png`, whatever the bytes are. Don't judge a file by its cover.
  static func newFileName() -> String {
    UUID().uuidString + ".png"
  }

  /// Returns the file's name, or `nil` on failure.
  func write(_ data: Data, fileName: String = newFileName()) -> String? {
    guard ensureDirectory() else { return nil }

    let destination = directory.appendingPathComponent(fileName)
    let temporary = directory.appendingPathComponent("\(fileName).tmp")
    guard
      FileManager.default.createFile(
        atPath: temporary.path,
        contents: data,
        attributes: [.posixPermissions: 0o600]
      )
    else { return nil }

    guard rename(temporary.path, destination.path) == 0 else {
      try? FileManager.default.removeItem(at: temporary)
      return nil
    }
    return fileName
  }

  /// The file may not exist.
  func url(fileName: String) -> URL {
    directory.appendingPathComponent(fileName)
  }

  func read(fileName: String) -> Data? {
    guard ensureDirectory() else { return nil }
    return try? Data(contentsOf: directory.appendingPathComponent(fileName))
  }

  /// Compares sizes first, so images that differ are almost never read.
  func contentsEqual(fileName: String, _ data: Data) -> Bool {
    guard fileSize(fileName: fileName) == Int64(data.count) else { return false }
    let saved = try? Data(contentsOf: url(fileName: fileName), options: .mappedIfSafe)
    return saved == data
  }

  /// 0 when the file is missing.
  func fileSize(fileName: String) -> Int64 {
    let fileURL = directory.appendingPathComponent(fileName)
    let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
    return Int64(values?.fileSize ?? 0)
  }

  /// Never creates the folder.
  func totalBytes() -> Int64 {
    guard
      let contents = try? FileManager.default.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: [.fileSizeKey]
      )
    else { return 0 }

    var total: Int64 = 0
    for url in contents {
      total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }
    return total
  }

  /// Deletes images missing from `referenced`. Keeps files written at or after
  /// `cutoff`, the time `referenced` was collected, because it can't list them.
  func sweep(keepingReferenced referenced: Set<String>, writtenBefore cutoff: Date) {
    guard ensureDirectory(),
      let contents = try? FileManager.default.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: [.contentModificationDateKey]
      )
    else { return }

    for url in contents where Self.isOrphan(url, referenced: referenced, cutoff: cutoff) {
      try? FileManager.default.removeItem(at: url)
    }
  }

  /// A file whose date can't be read is never an orphan.
  static func isOrphan(_ url: URL, referenced: Set<String>, cutoff: Date) -> Bool {
    guard !referenced.contains(url.lastPathComponent),
      let written = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    else { return false }
    return written < cutoff
  }
}
