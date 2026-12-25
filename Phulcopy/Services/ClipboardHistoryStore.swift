/*
 ClipboardHistoryStore.swift
 Phulcopy

 Persists clipboard history and favorites as JSON files; migrates them out of UserDefaults.
*/

import Foundation
import os

/// Files, because UserDefaults keeps every value in memory until the app quits.
nonisolated struct ClipboardHistoryStore: Sendable {
  enum List: String, CaseIterable {
    case clipboard
    case favorites

    /// Key older builds stored this list under.
    var legacyKey: String {
      switch self {
      case .clipboard: "clipboardItems"
      case .favorites: "favoriteItems"
      }
    }
  }

  enum LoadResult {
    case missing
    case loaded([ClipboardItem])
    /// Data exists but could not be decoded; it is kept for recovery.
    case unreadable
    /// Data exists, is unusable and could not be set aside, so saving would destroy it.
    case blocked
  }

  private static let writeChunkSize = 256 * 1024
  private static let staleTemporaryAge: TimeInterval = 3600

  // Recopying keeps the id but changes the timestamp. Migration can also add image metadata.
  private struct Record: Equatable, Sendable {
    let id: UUID
    let timestamp: Date
    let imageDigest: Data?
    let favorite: Bool
    let password: Bool?
    let imageFile: String?
    let inlineBytes: Int?

    init(_ item: ClipboardItem) {
      id = item.id
      timestamp = item.timestamp
      imageDigest = item.imageDigest
      favorite = item.isFavorite
      password = item.isGeneratedPassword
      imageFile = item.imageFileName
      inlineBytes = item.imageData?.count
    }
  }

  private struct Stamp: Equatable, Sendable {
    let inode: UInt64
    let size: Int64
    let modified: Date

    init?(_ url: URL) {
      guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
        attributes[.type] as? FileAttributeType == .typeRegular,
        let inode = attributes[.systemFileNumber] as? NSNumber,
        let size = attributes[.size] as? NSNumber,
        let modified = attributes[.modificationDate] as? Date
      else { return nil }
      self.inode = inode.uint64Value
      self.size = size.int64Value
      self.modified = modified
    }
  }

  private struct Layout: Sendable {
    let records: [Record]
    let starts: [Int]
    let stamp: Stamp
  }

  private let layouts = OSAllocatedUnfairLock(initialState: [List: Layout]())
  private static let prependSpace = 32 * 1024

  let directory: URL
  /// `UserDefaults` is documented as thread-safe but isn't marked `Sendable`.
  nonisolated(unsafe) let legacyDefaults: UserDefaults

  init(directory: URL, legacyDefaults: UserDefaults = .standard) {
    self.directory = directory
    self.legacyDefaults = legacyDefaults
  }

  /// Store in Application Support, or `nil` when that folder can't be found.
  static func standard() -> ClipboardHistoryStore? {
    FileManager.default
      .urls(for: .applicationSupportDirectory, in: .userDomainMask)
      .first
      .map { ClipboardHistoryStore(directory: $0.appendingPathComponent("Phulcopy/History", isDirectory: true)) }
  }

  func fileURL(for list: List) -> URL {
    directory.appendingPathComponent("\(list.rawValue).json")
  }

  // MARK: - Load

  /// Reads the file plus any legacy data, which can reappear after migration
  /// when an older build runs against the same container.
  func load(_ list: List) -> LoadResult {
    let url = fileURL(for: list)
    let original = Stamp(url)
    let hasFile = FileManager.default.fileExists(atPath: url.path)
    var items: [ClipboardItem] = []
    if hasFile {
      guard let saved = decodeFile(at: url) else {
        return setAside(url) ? .unreadable : .blocked
      }
      items = saved
      if let original, Stamp(url) == original {
        let records = saved.map(Record.init)
        layouts.withLock { cache in
          if cache[list]?.stamp != original {
            cache[list] = Layout(records: records, starts: [], stamp: original)
          }
        }
      }
    }

    guard let legacyData = legacyDefaults.data(forKey: list.legacyKey) else {
      return hasFile ? .loaded(items) : .missing
    }
    guard let legacy = try? JSONDecoder().decode([ClipboardItem].self, from: legacyData) else {
      return hasFile ? .loaded(items) : .unreadable
    }
    return .loaded(absorb(legacy, into: items, of: list))
  }

  private func decodeFile(at url: URL) -> [ClipboardItem]? {
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
    // Prefetch large mappings before decoding. Fresh APFS clones otherwise fault in pages
    // during the JSON scan. The hint is optional; Data can fall back to a heap buffer.
    if data.count >= Self.writeChunkSize {
      data.withUnsafeBytes { bytes in
        guard let start = bytes.baseAddress, Int(bitPattern: start) % Int(getpagesize()) == 0 else { return }
        _ = madvise(UnsafeMutableRawPointer(mutating: start), bytes.count, MADV_WILLNEED)
      }
    }
    return try? JSONDecoder().decode([ClipboardItem].self, from: data)
  }

  /// Legacy data is removed only after the new file reads back complete; a
  /// failed write leaves it in place for the next launch.
  private func absorb(_ legacy: [ClipboardItem], into saved: [ClipboardItem], of list: List) -> [ClipboardItem] {
    let savedIds = Set(saved.map(\.id))
    let merged = legacy.filter { !savedIds.contains($0.id) } + saved
    if save(merged, as: list), decodeFile(at: fileURL(for: list))?.map(\.id) == merged.map(\.id) {
      legacyDefaults.removeObject(forKey: list.legacyKey)
    }
    return merged
  }

  /// A damaged list may be recoverable, but its image references cannot be trusted.
  var hasQuarantinedLists: Bool {
    let manager = FileManager.default
    guard manager.fileExists(atPath: directory.path) else { return false }
    guard let names = try? manager.contentsOfDirectory(atPath: directory.path) else { return true }
    return names.contains { name in
      name.hasSuffix(".json") && List.allCases.contains { name.hasPrefix($0.rawValue + "-unreadable-") }
    }
  }

  private func setAside(_ url: URL) -> Bool {
    let backup = directory.appendingPathComponent(
      "\(url.deletingPathExtension().lastPathComponent)-unreadable-\(UUID().uuidString).json"
    )
    return (try? FileManager.default.moveItem(at: url, to: backup)) != nil
  }

  // MARK: - Save

  /// Returns true when the snapshot is durable, including when it is already on disk.
  @discardableResult
  func save(_ items: [ClipboardItem], as list: List) -> Bool {
    let manager = FileManager.default
    let url = fileURL(for: list)
    let records = items.map(Record.init)
    let previous = layouts.withLock { $0[list] }
    let current = previous?.stamp == Stamp(url) ? previous : nil
    if current?.records == records { return true }
    do {
      // Owner-only: history and favorites can hold passwords.
      try manager.createDirectory(
        at: directory,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
      removeStaleTemporaryFiles()
      // Unique name: a second running instance must not share this file.
      let temporary = directory.appendingPathComponent("\(list.rawValue)-\(UUID().uuidString).tmp")
      do {
        let starts =
          try prepend(items, records: records, previous: current, from: url, to: temporary)
          ?? write(items, to: temporary)
        let stamp = Stamp(temporary)
        // Atomic replace, so a crash leaves either the old or the new file.
        guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        layouts.withLock { cache in
          cache[list] = stamp.map { Layout(records: records, starts: starts, stamp: $0) }
        }
      } catch {
        try? manager.removeItem(at: temporary)
        throw error
      }
      return true
    } catch {
      return false
    }
  }

  /*
   Large lists leave whitespace after "[". On APFS, clone the last snapshot and fill
   that space with new rows. The old rows keep their offsets, even when trimming
   the tail. Any other edit, exhausted space or unsupported volume uses a full save.
  */
  private func prepend(
    _ items: [ClipboardItem], records: [Record], previous: Layout?, from source: URL, to target: URL
  ) throws -> [Int]? {
    guard let previous, let start = previous.starts.first, start > 1,
      let first = previous.records.first, let added = records.firstIndex(of: first),
      records.dropFirst(added).elementsEqual(previous.records.prefix(records.count - added))
    else { return nil }

    let encoder = JSONEncoder()
    var prefix = Data()
    var offsets: [Int] = []
    for item in items.prefix(added) {
      guard item.content.utf8.count < start, item.imageData == nil else { return nil }
      offsets.append(prefix.count)
      prefix.append(try encoder.encode(item))
      prefix.append(UInt8(ascii: ","))
      guard prefix.count < start else { return nil }
    }
    guard clonefile(source.path, target.path, 0) == 0 else { return nil }
    guard Stamp(source) == previous.stamp else { throw CocoaError(.fileReadUnknown) }
    let handle = try FileHandle(forWritingTo: target)
    defer { try? handle.close() }
    let position = start - prefix.count
    try handle.seek(toOffset: UInt64(position))
    try handle.write(contentsOf: prefix)
    let retained = records.count - added
    if retained < previous.starts.count {
      let end = UInt64(previous.starts[retained])
      try handle.seek(toOffset: end - 1)
      try handle.write(contentsOf: Data("]".utf8))
      try handle.truncate(atOffset: end)
    }
    try handle.synchronize()
    return offsets.map { position + $0 } + previous.starts.prefix(retained)
  }

  /// Encodes item by item, because a single buffer would be several times the size
  /// of the history and its memory wouldn't be returned after the save.
  private func write(_ items: [ClipboardItem], to url: URL) throws -> [Int] {
    guard
      FileManager.default.createFile(
        atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]
      )
    else { throw CocoaError(.fileWriteUnknown) }
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }

    let encoder = JSONEncoder()
    var buffer = Data("[".utf8)
    if items.lazy.map({ $0.content.utf8.count }).reduce(0, +) >= Self.writeChunkSize {
      buffer.append(Data(repeating: 32, count: Self.prependSpace))
    }
    var starts: [Int] = []
    var written = 0
    for (index, item) in items.enumerated() {
      try autoreleasepool {
        if index > 0 { buffer.append(UInt8(ascii: ",")) }
        starts.append(written + buffer.count)
        buffer.append(try encoder.encode(item))
        if buffer.count >= Self.writeChunkSize {
          try handle.write(contentsOf: buffer)
          written += buffer.count
          buffer = Data()
        }
      }
    }
    buffer.append(UInt8(ascii: "]"))
    try handle.write(contentsOf: buffer)
    try handle.synchronize()
    return starts
  }

  /// Leftovers from a crash mid-save hold clippings. The age limit spares a
  /// save another instance has in progress.
  private func removeStaleTemporaryFiles() {
    let manager = FileManager.default
    let files =
      (try? manager.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.contentModificationDateKey]
      )) ?? []
    for file in files where file.pathExtension == "tmp" {
      guard
        let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
        modified.timeIntervalSinceNow < -Self.staleTemporaryAge
      else { continue }
      try? manager.removeItem(at: file)
    }
  }
}
