/*
 StorageMeter.swift
 Phulcopy

 Measures how much space clippings take and picks what to evict over the cap.
*/

import Foundation

nonisolated struct StorageBreakdown: Equatable {
  let imagesBytes: Int64
  let filesBytes: Int64
  let textBytes: Int64
  let favoritesBytes: Int64
  var imagesCount = 0
  var filesCount = 0
  var textCount = 0
  var favoritesCount = 0

  var usedBytes: Int64 {
    imagesBytes + filesBytes + textBytes + favoritesBytes
  }
}

nonisolated final class StorageMeter {
  private let encoder = JSONEncoder()
  private let imageStore: ClipboardImageStore?

  /// Payloads are immutable per id, but changing favorite metadata changes the JSON size.
  private struct Measurement: Sendable {
    let bytes: Int64
    let favorite: Bool
    let password: Bool?
  }
  private var footprints: [UUID: Measurement] = [:]

  init(imageStore: ClipboardImageStore? = .standard()) {
    self.imageStore = imageStore
  }

  // MARK: - Breakdown

  /// Snapshot the cache so Settings can enumerate files without sharing mutable state.
  func breakdownJob(history: [ClipboardItem], favorites: [ClipboardItem]) -> @Sendable () -> StorageBreakdown {
    { [imageStore, footprints] in
      let snapshot = StorageMeter(imageStore: imageStore)
      snapshot.footprints = footprints
      return snapshot.breakdown(history: history, favorites: favorites)
    }
  }

  /// Images are measured on disk, history and favorites as encoded JSON. A
  /// favorited text item is saved in both lists, so it counts in both.
  func breakdown(history: [ClipboardItem], favorites: [ClipboardItem]) -> StorageBreakdown {
    var filesBytes: Int64 = 0
    var textBytes: Int64 = 0
    var filesCount = 0
    var textCount = 0
    for item in history {
      if item.filePaths != nil {
        filesBytes += footprint(of: item)
        filesCount += 1
      } else if !item.isImageItem {
        textBytes += footprint(of: item)
        textCount += 1
      }
    }

    // Array brackets and commas are the only bytes outside the records.
    var favoritesBytes = Int64(2 + max(0, favorites.count - 1))
    for item in favorites {
      favoritesBytes += item.isImageItem ? encodedLength(of: item) : footprint(of: item)
    }

    // A favorited image is in both lists but has one file, so count it once.
    let imageIds = Set((history + favorites).filter { $0.isImageItem }.map(\.id))

    return StorageBreakdown(
      imagesBytes: usedImageBytes(items: history + favorites),
      filesBytes: filesBytes,
      textBytes: textBytes,
      favoritesBytes: favoritesBytes,
      imagesCount: imageIds.count,
      filesCount: filesCount,
      textCount: textCount,
      favoritesCount: favorites.count
    )
  }

  /// Image files plus any inline fallback bytes (counted once per item id).
  private func usedImageBytes(items: [ClipboardItem]) -> Int64 {
    var total = imageStore?.totalBytes() ?? 0
    var seen = Set<UUID>()
    for item in items where seen.insert(item.id).inserted {
      if let data = item.imageData {
        total += Int64(data.count)
      }
    }
    return total
  }

  /// Repairs can replace a missing or damaged file without changing its clipping id.
  func invalidate(_ id: UUID) {
    footprints[id] = nil
  }

  // MARK: - Eviction

  /// The oldest history items to remove until usage fits `capBytes`. Never
  /// picks favorites, so usage can stay above the cap. `history` is newest first.
  func itemsToEvict(
    history: [ClipboardItem],
    favorites: [ClipboardItem],
    capBytes: Int64
  ) -> Set<UUID> {
    var used = measureUsedBytes(items: history + favorites)
    guard used > capBytes else { return [] }

    // Even after every other ordinary item is removed, favorites still consume space.
    // Discard items that cannot fit before sacrificing any older, smaller entries.
    let removable = history.reduce(Int64(0)) { total, item in
      item.isFavorite ? total : total + footprint(of: item)
    }
    let available = max(0, capBytes - (used - removable))
    var evictIds = Set<UUID>()
    for item in history where !item.isFavorite && footprint(of: item) > available {
      evictIds.insert(item.id)
      used -= footprint(of: item)
    }
    for item in history.reversed() {
      guard used > capBytes else { break }
      guard !item.isFavorite, !evictIds.contains(item.id) else { continue }

      used -= footprint(of: item)
      evictIds.insert(item.id)
    }
    return evictIds
  }

  /// Total for the cap check. Measures only items it hasn't seen, and forgets
  /// removed ones. Unlike `breakdown`, it skips image files that no item uses,
  /// since evicting items can't free those.
  private func measureUsedBytes(items: [ClipboardItem]) -> Int64 {
    var measured: [UUID: Measurement] = [:]
    var total: Int64 = 0
    for item in items {
      if let known = measured[item.id] {
        // In both lists: text is saved twice, an image has one file.
        if !item.isImageItem { total += known.bytes }
        continue
      }
      let bytes = footprint(of: item)
      measured[item.id] = footprints[item.id]
      total += bytes
    }
    footprints = measured
    return total
  }

  private func footprint(of item: ClipboardItem) -> Int64 {
    if let known = footprints[item.id], known.favorite == item.isFavorite,
      known.password == item.isGeneratedPassword
    {
      return known.bytes
    }
    var bytes: Int64
    if item.isImageItem {
      bytes = item.imageFileName.map { imageStore?.fileSize(fileName: $0) ?? 0 } ?? 0
      if let data = item.imageData {
        bytes += Int64(data.count)
      }
    } else {
      bytes = encodedLength(of: item)
    }
    footprints[item.id] = Measurement(bytes: bytes, favorite: item.isFavorite, password: item.isGeneratedPassword)
    return bytes
  }

  private func encodedLength(of item: ClipboardItem) -> Int64 {
    Int64((try? encoder.encode(item))?.count ?? 0)
  }
}
