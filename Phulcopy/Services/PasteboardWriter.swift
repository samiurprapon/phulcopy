/*
 PasteboardWriter.swift
 Phulcopy

 Puts text, files and images on the pasteboard.
*/

import AppKit

/// Every write replaces the pasteboard content and returns the new `changeCount` on success.
/// Pass it to `PasteboardMonitor.markSeen(_:)`, or polling captures the app's own copy
/// and the app ends up talking to itself.
final class PasteboardWriter {
  private let pasteboard: NSPasteboard

  /// The pasteboard doesn't retain data providers, so keep the current image's
  /// provider alive until the pasteboard contents are replaced.
  private var imageProvider: LazyImageFlavorProvider?

  var hasImageProvider: Bool { imageProvider != nil }

  init(pasteboard: NSPasteboard = .general) {
    self.pasteboard = pasteboard
  }

  func writeText(_ text: String) -> Int? {
    imageProvider = nil
    pasteboard.clearContents()
    guard pasteboard.setString(text, forType: .string) else { return nil }
    return pasteboard.changeCount
  }

  /// The concealed flavor asks other clipboard managers (nspasteboard.org
  /// convention) not to record the text.
  func writeConcealedText(_ text: String) -> Int? {
    imageProvider = nil
    pasteboard.clearContents()
    let item = NSPasteboardItem()
    guard item.setString(text, forType: .string),
      item.setString("", forType: .concealed),
      pasteboard.writeObjects([item])
    else { return nil }
    return pasteboard.changeCount
  }

  /// Pastes the files themselves; the path string is for apps that only read text.
  func writeFiles(paths: [String]) -> Int? {
    imageProvider = nil
    pasteboard.clearContents()
    guard !paths.isEmpty, pasteboard.writeObjects(paths.map { NSURL(fileURLWithPath: $0) }) else { return nil }
    pasteboard.setString(paths.joined(separator: "\n"), forType: .string)
    return pasteboard.changeCount
  }

  func writeImage(_ data: Data) -> Int? {
    imageProvider = nil
    pasteboard.clearContents()
    let pasteboardItem = NSPasteboardItem()

    if let format = Self.imageFormat(of: data) {
      guard pasteboardItem.setData(data, forType: format) else { return nil }
      let counterpart: NSPasteboard.PasteboardType = format == .png ? .tiff : .png
      let provider = LazyImageFlavorProvider(source: data) { [weak self] finished in
        if Thread.isMainThread {
          MainActor.assumeIsolated {
            if self?.imageProvider === finished {
              self?.imageProvider = nil
            }
          }
        } else {
          DispatchQueue.main.async {
            if self?.imageProvider === finished {
              self?.imageProvider = nil
            }
          }
        }
      }
      pasteboardItem.setDataProvider(provider, forTypes: [counterpart])
      imageProvider = provider
    } else if let tiffData = NSImage(data: data)?.tiffRepresentation {
      // Neither PNG nor TIFF bytes, so convert through `NSImage`.
      guard pasteboardItem.setData(tiffData, forType: .tiff) else { return nil }
    } else {
      return nil
    }

    guard pasteboard.writeObjects([pasteboardItem]) else {
      imageProvider = nil
      return nil
    }
    return pasteboard.changeCount
  }

  private static func imageFormat(of data: Data) -> NSPasteboard.PasteboardType? {
    guard data.count >= 4 else { return nil }
    let magic = [UInt8](data.prefix(4))
    if magic == [0x89, 0x50, 0x4E, 0x47] { return .png }
    if magic == [0x49, 0x49, 0x2A, 0x00] || magic == [0x4D, 0x4D, 0x00, 0x2A] { return .tiff }
    return nil
  }
}

/// Converts between PNG and TIFF only when the app being pasted into asks for
/// the other format.
private nonisolated final class LazyImageFlavorProvider: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
  private var source: Data?
  private let onFinished: @Sendable (LazyImageFlavorProvider) -> Void

  init(source: Data, onFinished: @escaping @Sendable (LazyImageFlavorProvider) -> Void) {
    self.source = source
    self.onFinished = onFinished
  }

  func pasteboard(
    _ pasteboard: NSPasteboard?,
    item: NSPasteboardItem,
    provideDataForType type: NSPasteboard.PasteboardType
  ) {
    guard let converted = convertedData(for: type) else { return }
    item.setData(converted, forType: type)
  }

  func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
    source = nil
    onFinished(self)
  }

  private func convertedData(for type: NSPasteboard.PasteboardType) -> Data? {
    guard let source, let image = NSImage(data: source) else { return nil }
    if type == .tiff {
      return image.tiffRepresentation
    }
    if type == .png {
      guard let tiffData = image.tiffRepresentation,
        let bitmap = NSBitmapImageRep(data: tiffData)
      else { return nil }
      return bitmap.representation(using: .png, properties: [:])
    }
    return nil
  }
}
