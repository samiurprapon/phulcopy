/*
 ThumbnailStore.swift
 Phulcopy

 Decodes and keeps the thumbnails and file icons shown in item rows.
*/

import AppKit
import CryptoKit
import ImageIO
import Observation
import UniformTypeIdentifiers

@Observable
final class ThumbnailStore {
  /*
   Rows read these on every body evaluation, so nothing may decode or hit disk there.
   Never use `NSCache` here: macOS can empty it at any time. Every new thumbnail
   re-renders all image rows, so each missing one is decoded again, which re-renders
   the rows again, forever. That once used 60% CPU with the window closed.
  */
  private var thumbnails: [UUID: NSImage] = [:]
  private var pathThumbnails: [String: NSImage] = [:]

  // The failed sets stop broken images from being requested again on every body evaluation.
  @ObservationIgnored private var pendingThumbnails: Set<UUID> = []
  @ObservationIgnored private var pendingPaths: Set<String> = []
  @ObservationIgnored private var failedThumbnails: Set<UUID> = []
  @ObservationIgnored private var failedPaths: Set<String> = []
  /// Tracks the latest `dropUnused` pass so in-flight decodes for deleted items are discarded.
  @ObservationIgnored private var cleanupGeneration: UInt64 = 0
  @ObservationIgnored private var lastLiveIds: Set<UUID> = []
  @ObservationIgnored private var lastLivePaths: Set<String> = []

  /// Keyed by path, not extension, because a file can have its own icon.
  @ObservationIgnored private let fileIconCache = NSCache<NSString, NSImage>()

  /// Serial on purpose: PNG/TIFF thumbnails need a full-size decode, so
  /// parallel ones stack up tens of MB each and the heap keeps that peak.
  @ObservationIgnored private static let queue = DispatchQueue(label: "io.prapon.Phulcopy.thumbnails", qos: .utility)

  @ObservationIgnored private let imageStore: ClipboardImageStore?
  @ObservationIgnored private let fileThumbnailDirectory: URL?

  init(
    imageStore: ClipboardImageStore? = .standard(),
    fileThumbnailDirectory: URL? = ThumbnailStore.defaultFileThumbnailDirectory()
  ) {
    self.imageStore = imageStore
    self.fileThumbnailDirectory = fileThumbnailDirectory
  }

  nonisolated static func defaultFileThumbnailDirectory() -> URL? {
    FileManager.default
      .urls(for: .applicationSupportDirectory, in: .userDomainMask)
      .first
      .map { $0.appendingPathComponent("Phulcopy/FileThumbnails", isDirectory: true) }
  }

  // MARK: - Image Items

  func hasCachedThumbnail(for id: UUID) -> Bool {
    thumbnails[id] != nil
  }

  /// Row thumbnail. Returns `nil` while it decodes off the main thread, then
  /// re-renders the calling view when it is ready.
  func image(for item: ClipboardItem) -> NSImage? {
    if let thumbnail = thumbnails[item.id] { return thumbnail }
    requestThumbnail(for: item)
    return nil
  }

  /// Starts decoding without reading the result, so a caller that isn't a view
  /// can have the thumbnail ready early.
  func requestThumbnail(for item: ClipboardItem) {
    let id = item.id
    guard !pendingThumbnails.contains(id), !failedThumbnails.contains(id)
    else { return }
    pendingThumbnails.insert(id)
    let requestGeneration = cleanupGeneration
    let imageURL = item.imageFileName.flatMap { imageStore?.url(fileName: $0) }

    Self.queue.async {
      let thumbnail = autoreleasepool { () -> NSImage? in
        let source: CGImageSource?
        if let data = item.imageData {
          source = CGImageSourceCreateWithData(data as CFData, Self.sourceOptions)
        } else {
          // By URL, so the file's bytes are never loaded into the heap.
          source = imageURL.flatMap { CGImageSourceCreateWithURL($0 as CFURL, Self.sourceOptions) }
        }
        return Self.downsampledThumbnail(from: source, maxPixelSize: 128)
      }
      DispatchQueue.main.async {
        self.pendingThumbnails.remove(id)
        guard requestGeneration == self.cleanupGeneration || self.lastLiveIds.contains(id) else {
          return
        }
        if let thumbnail {
          self.thumbnails[id] = thumbnail
        } else {
          self.failedThumbnails.insert(id)
        }
      }
    }
  }

  // MARK: - File Items

  func fileIcon(for path: String) -> NSImage {
    if let cached = fileIconCache.object(forKey: path as NSString) {
      return cached
    }
    let icon = NSWorkspace.shared.icon(forFile: path)
    icon.size = NSSize(width: 44, height: 44)
    fileIconCache.setObject(icon, forKey: path as NSString)
    return icon
  }

  /// Preview of an image file, loaded like `image(for:)`. Stays `nil` for
  /// missing files and files that aren't images.
  func fileThumbnail(for path: String) -> NSImage? {
    if let thumbnail = pathThumbnails[path] { return thumbnail }
    requestFileThumbnail(for: path)
    return nil
  }

  /// Captures thumbnails for copied file URLs while the pasteboard's scoped URL
  /// and preview flavors are still available, caching them inside the sandbox container.
  /// Always decodes again, because the file can have changed since its last copy.
  func cacheFileThumbnails(urls: [URL], previewData: Data?) {
    let limit = 5
    let singlePreview = urls.count == 1 ? previewData : nil
    let cacheDir = fileThumbnailDirectory

    for url in urls.prefix(limit) {
      let path = url.path
      // No check for a pending decode: the queue is serial, so this newer one finishes last.
      pendingPaths.insert(path)
      failedPaths.remove(path)
      let requestGeneration = cleanupGeneration
      let fallback = Self.isImagePath(path) ? singlePreview : nil

      Self.queue.async {
        let thumbnail = autoreleasepool { () -> NSImage? in
          let scoped = url.startAccessingSecurityScopedResource()
          defer { if scoped { url.stopAccessingSecurityScopedResource() } }

          let cgImage: CGImage?
          if scoped || FileManager.default.isReadableFile(atPath: path),
            let decoded = Self.downsampledCGImage(
              from: CGImageSourceCreateWithURL(url as CFURL, Self.sourceOptions),
              maxPixelSize: 128
            )
          {
            cgImage = decoded
          } else if let fallback {
            cgImage = Self.downsampledCGImage(
              from: CGImageSourceCreateWithData(fallback as CFData, Self.sourceOptions),
              maxPixelSize: 128
            )
          } else {
            cgImage = nil
          }

          guard let cgImage else { return nil }
          if let cacheDir {
            Self.saveCachedThumbnail(cgImage, for: path, in: cacheDir)
          }
          return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
          )
        }
        DispatchQueue.main.async {
          self.pendingPaths.remove(path)
          guard requestGeneration == self.cleanupGeneration || self.lastLivePaths.contains(path) else {
            return
          }
          if let thumbnail {
            self.pathThumbnails[path] = thumbnail
            self.failedPaths.remove(path)
          } else if self.pathThumbnails[path] == nil {
            self.failedPaths.insert(path)
          }
        }
      }
    }
  }

  /// Like `requestThumbnail(for:)`, for a file path. Checks the sandbox-local
  /// thumbnail cache first so previews survive app restarts under App Sandbox.
  func requestFileThumbnail(for path: String) {
    guard !pendingPaths.contains(path), !failedPaths.contains(path)
    else { return }
    pendingPaths.insert(path)
    let requestGeneration = cleanupGeneration
    let cacheDir = fileThumbnailDirectory

    Self.queue.async {
      let thumbnail = autoreleasepool { () -> NSImage? in
        if let cacheDir {
          let cachedURL = cacheDir.appendingPathComponent(Self.cacheFileName(for: path))
          if let cached = Self.downsampledThumbnail(
            from: CGImageSourceCreateWithURL(cachedURL as CFURL, Self.sourceOptions),
            maxPixelSize: 128
          ) {
            return cached
          }
        }
        guard FileManager.default.isReadableFile(atPath: path),
          let cgImage = Self.downsampledCGImage(
            from: CGImageSourceCreateWithURL(
              URL(fileURLWithPath: path) as CFURL, Self.sourceOptions
            ),
            maxPixelSize: 128
          )
        else { return nil }
        if let cacheDir {
          Self.saveCachedThumbnail(cgImage, for: path, in: cacheDir)
        }
        return NSImage(
          cgImage: cgImage,
          size: NSSize(width: cgImage.width, height: cgImage.height)
        )
      }
      DispatchQueue.main.async {
        self.pendingPaths.remove(path)
        guard requestGeneration == self.cleanupGeneration || self.lastLivePaths.contains(path) else {
          return
        }
        if let thumbnail {
          self.pathThumbnails[path] = thumbnail
        } else {
          self.failedPaths.insert(path)
        }
      }
    }
  }

  // MARK: - Cleanup

  /// Frees everything not used by `items`. Nothing else does, so pass every
  /// item that can be on screen: a visible thumbnail must never be dropped.
  func dropUnused(keeping items: [ClipboardItem]) {
    let liveIds = Set(items.map(\.id))
    let livePaths = Set(items.flatMap { $0.filePaths ?? [] })
    let pathsChanged = cleanupGeneration == 0 || lastLivePaths != livePaths
    cleanupGeneration &+= 1
    lastLiveIds = liveIds
    lastLivePaths = livePaths

    failedThumbnails.formIntersection(liveIds)
    for id in Array(thumbnails.keys) where !liveIds.contains(id) {
      thumbnails[id] = nil
    }

    let unusedPaths = failedPaths.union(pathThumbnails.keys).subtracting(livePaths)
    failedPaths.subtract(unusedPaths)
    for path in unusedPaths {
      fileIconCache.removeObject(forKey: path as NSString)
      if pathThumbnails[path] != nil { pathThumbnails[path] = nil }
    }

    guard pathsChanged, let cacheDir = fileThumbnailDirectory else { return }
    // Serialize with thumbnail writes so cleanup cannot race a pending decode.
    Self.queue.async {
      let liveNames = Set(livePaths.map(Self.cacheFileName(for:)))
      if let contents = try? FileManager.default.contentsOfDirectory(
        at: cacheDir,
        includingPropertiesForKeys: nil
      ) {
        for fileURL in contents where !liveNames.contains(fileURL.lastPathComponent) {
          try? FileManager.default.removeItem(at: fileURL)
        }
      }
    }
  }

  // MARK: - Decoding

  /// Keeps ImageIO from caching the full-size decode behind a thumbnail.
  private nonisolated static var sourceOptions: CFDictionary {
    [kCGImageSourceShouldCache: false] as CFDictionary
  }

  private nonisolated static func isImagePath(_ path: String) -> Bool {
    let ext = (path as NSString).pathExtension
    guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
    return type.conforms(to: .image)
  }

  private nonisolated static func cacheFileName(for path: String) -> String {
    let digest = SHA256.hash(data: Data(path.utf8))
    return digest.map { String(format: "%02x", $0) }.joined() + ".png"
  }

  private nonisolated static func saveCachedThumbnail(_ image: CGImage, for path: String, in directory: URL) {
    do {
      try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
    } catch {
      return
    }
    let bitmap = NSBitmapImageRep(cgImage: image)
    guard let png = bitmap.representation(using: .png, properties: [:]) else { return }
    let url = directory.appendingPathComponent(cacheFileName(for: path))
    try? png.write(to: url, options: .atomic)
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }

  /// Applies EXIF orientation.
  private nonisolated static func downsampledCGImage(
    from source: CGImageSource?,
    maxPixelSize: Int
  ) -> CGImage? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
    ]
    guard let source else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  /// Applies EXIF orientation.
  private nonisolated static func downsampledThumbnail(
    from source: CGImageSource?,
    maxPixelSize: Int
  ) -> NSImage? {
    guard let cgImage = downsampledCGImage(from: source, maxPixelSize: maxPixelSize) else {
      return nil
    }
    return NSImage(
      cgImage: cgImage,
      size: NSSize(width: cgImage.width, height: cgImage.height)
    )
  }
}
