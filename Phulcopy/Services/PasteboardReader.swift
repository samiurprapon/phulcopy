/*
 PasteboardReader.swift
 Phulcopy

 Turns the current pasteboard content into something the history can store.
*/

import AppKit
import ImageIO

enum PasteboardReader {
  enum Capture {
    case files(paths: [String])
    case image(CapturedImage)
    case pendingImage(Data, fallback: String?)
    case text(String)
  }

  /// Pasteboard bytes as they came, never re-encoded.
  struct CapturedImage {
    let data: Data
    let width: Int
    let height: Int
  }

  /// Returns `nil` for sensitive copies and when there is nothing to store.
  static func read(from pasteboard: NSPasteboard) -> Capture? {
    guard !isSensitive(types: pasteboard.types ?? []) else { return nil }

    // Files first: they can also carry image and text flavors.
    let paths = fileURLs(from: pasteboard).map(\.path)

    if !paths.isEmpty {
      return .files(paths: paths)
    }
    if let data = previewImageData(from: pasteboard), !data.isEmpty {
      if data.count >= AppConstants.Clipboard.backgroundDigestBytes {
        let fallback = pasteboard.types?.contains(.string) == true ? pasteboard.string(forType: .string) : nil
        return .pendingImage(data, fallback: fallback)
      }
      let size = pixelSize(of: data)
      if size.width > 0, size.height > 0 {
        return .image(CapturedImage(data: data, width: size.width, height: size.height))
      }
    }
    if let string = pasteboard.string(forType: .string), !string.isEmpty {
      return .text(string)
    }
    return nil
  }

  /// True for copies marked (nspasteboard.org convention) as secret or
  /// short-lived, e.g. by password managers. These must never be stored.
  nonisolated static func isSensitive(types: [NSPasteboard.PasteboardType]) -> Bool {
    types.contains(.concealed) || types.contains(.transient)
  }

  // MARK: - Files

  private static func containsFileFlavors(_ pasteboard: NSPasteboard) -> Bool {
    guard let types = pasteboard.types else { return false }
    return types.contains(.fileURL) || types.contains(.legacyFilenames)
  }

  static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
    // `readObjects` is slow, so skip it for the common text copy.
    guard containsFileFlavors(pasteboard) else { return [] }

    func fileURL(from value: String) -> URL? {
      let cleaned = value.trimmingCharacters(
        in: CharacterSet.whitespacesAndNewlines.union(
          CharacterSet(charactersIn: "\0")
        ))
      if let url = URL(string: cleaned), url.isFileURL {
        return url
      }
      if NSString(string: cleaned).isAbsolutePath {
        return URL(fileURLWithPath: cleaned)
      }
      return nil
    }

    let objects =
      pasteboard.readObjects(
        forClasses: [NSURL.self],
        options: [.urlReadingFileURLsOnly: true]
      ) ?? []
    var urls = objects.compactMap { object -> URL? in
      guard let url = object as? URL, url.isFileURL else { return nil }
      return url
    }

    if urls.isEmpty {
      urls =
        pasteboard.pasteboardItems?.compactMap { item in
          if let value = item.string(forType: .fileURL) {
            return fileURL(from: value)
          }
          guard let data = item.data(forType: .fileURL),
            let value = String(data: data, encoding: .utf8)
          else { return nil }
          return fileURL(from: value)
        } ?? []
    }

    if urls.isEmpty,
      let paths = pasteboard.propertyList(forType: .legacyFilenames) as? [String]
    {
      urls = paths.map { URL(fileURLWithPath: $0) }
    }

    return urls
  }

  // MARK: - Images

  private static func containsImageFlavors(_ pasteboard: NSPasteboard) -> Bool {
    guard let types = pasteboard.types else { return false }
    return types.contains(.png) || types.contains(.tiff)
  }

  static func previewImageData(from pasteboard: NSPasteboard) -> Data? {
    guard containsImageFlavors(pasteboard) else { return nil }
    return pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
  }

  nonisolated static func pixelSize(of data: Data) -> (width: Int, height: Int) {
    if let source = CGImageSourceCreateWithData(data as CFData, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int
    {
      return (width, height)
    }
    if let bitmap = NSBitmapImageRep(data: data), bitmap.pixelsWide > 0 {
      return (bitmap.pixelsWide, bitmap.pixelsHigh)
    }
    return (0, 0)
  }
}

nonisolated extension NSPasteboard.PasteboardType {
  static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
  static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
}
nonisolated

  extension NSPasteboard.PasteboardType
{
  /// Legacy Finder file-list flavor still written by some apps.
  fileprivate static let legacyFilenames = NSPasteboard.PasteboardType("NSFilenamesPboardType")
}
