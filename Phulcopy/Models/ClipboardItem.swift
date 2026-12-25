//
//  ClipboardItem.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//
import CryptoKit
import SwiftUI

nonisolated struct ClipboardItem: Identifiable, Codable, Equatable {
  var id = UUID()
  let content: String
  let timestamp: Date
  var isFavorite: Bool = false
  /// Legacy favorites have no provenance. Treat those as sensitive when copied.
  var isGeneratedPassword: Bool?
  /// Set until the image file is written, and kept if that fails; normally `imageFileName` is set.
  var imageData: Data?
  var imageFileName: String?
  /// Cached for file-backed comparisons. Older records are indexed during background loading.
  var imageDigest: Data?
  let filePaths: [String]?

  var isImageItem: Bool { imageData != nil || imageFileName != nil }

  init(
    content: String,
    timestamp: Date,
    isFavorite: Bool = false,
    imageData: Data? = nil,
    imageFileName: String? = nil,
    filePaths: [String]? = nil
  ) {
    self.content = content
    self.timestamp = timestamp
    self.isFavorite = isFavorite
    self.imageData = imageData
    self.imageDigest = imageData.map(Self.digest)
    self.imageFileName = imageFileName
    self.filePaths = filePaths
  }

  static func digest(_ data: Data) -> Data {
    Data(SHA256.hash(data: data))
  }

  /// Nothing else that is displayed changes for an id, and comparing `imageData`
  /// for every row would be slow. Copying a value again gives its item a new `timestamp`.
  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.id == rhs.id && lhs.timestamp == rhs.timestamp && lhs.isFavorite == rhs.isFavorite
      && lhs.isGeneratedPassword == rhs.isGeneratedPassword
  }

  /// For example "Image 3024 x 1964".
  static func imageCaption(width: Int, height: Int) -> String {
    String(format: AppConstants.Clipboard.imageTitleFormat, width, height)
  }

  /// Trimmed and shortened. Rows call this on every redraw and a clipping can be
  /// several MB, so it reads only the two ends, never the whole text.
  var displayContent: String {
    let scalars = content.unicodeScalars
    let blank = CharacterSet.whitespacesAndNewlines
    guard let first = scalars.firstIndex(where: { !blank.contains($0) }),
      let last = scalars.lastIndex(where: { !blank.contains($0) })
    else { return "" }

    let trimmed = Substring(scalars[first...last])
    let shortened = trimmed.prefix(AppConstants.Clipboard.maxDisplayLength)
    return shortened.endIndex < trimmed.endIndex ? shortened + "..." : String(trimmed)
  }

  /// Shared because creating one for every row is slow.
  @MainActor private static let relativeFormatter: RelativeDateTimeFormatter = {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .abbreviated
    return formatter
  }()

  @MainActor var timeAgo: String {
    timeAgo(relativeTo: Date())
  }

  @MainActor func timeAgo(relativeTo now: Date) -> String {
    Self.relativeFormatter.localizedString(for: timestamp, relativeTo: now)
  }
}
