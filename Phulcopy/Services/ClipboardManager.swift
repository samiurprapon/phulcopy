/*
 ClipboardManager.swift
 Phulcopy

 Created by Samiur Prapon on 31/5/25.
*/

import ImageIO
import Observation
import SwiftUI

@Observable
final class ClipboardManager {
	var clipboardItems: [ClipboardItem] = []
	var favoriteItems: [ClipboardItem] = []
	var activeItemId: UUID? = nil

	@ObservationIgnored private var lastPasteboardChangeCount: Int = 0
	@ObservationIgnored private var timer: Timer?
	@ObservationIgnored private var privateModeObserver: (any NSObjectProtocol)?

	@ObservationIgnored @AppStorage(AppConstants.UserDefaultsKeys.rememberClippings) private var rememberClippings: Int = AppConstants.Clipboard.defaultStorageLimit
	@ObservationIgnored @AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
	@ObservationIgnored @AppStorage(AppConstants.UserDefaultsKeys.maxStorageMB) private var maxStorageMB: Int = AppConstants.Storage.defaultMaxStorageMB

	/// Shared for size measurement, which only happens on the main thread.
	@ObservationIgnored private static let encoder = JSONEncoder()

	/// Decoded row thumbnails, keyed by item id — rows must not decode image
	/// bytes on every body evaluation.
	@ObservationIgnored private let imageCache = NSCache<NSUUID, NSImage>()

	/// Decode-finish counters, keyed by item id / file path. Observable on
	/// purpose: NSCache is not, so bumping these is what re-renders a row after
	/// its background decode lands.
	private var thumbnailVersions: [UUID: Int] = [:]
	private var pathThumbnailVersions: [String: Int] = [:]

	/// In-flight and failed-decode guards — the failed set stops broken payloads
	/// from being re-requested on every body evaluation.
	@ObservationIgnored private var pendingThumbnails: Set<UUID> = []
	@ObservationIgnored private var pendingPathThumbnails: Set<String> = []
	@ObservationIgnored private var failedThumbnails: Set<UUID> = []
	@ObservationIgnored private var failedPathThumbnails: Set<String> = []

	/// The pasteboard does not retain data providers, so recent ones are kept
	/// alive here in case a consumer still requests the lazy flavor.
	@ObservationIgnored private var flavorProviders: [LazyImageFlavorProvider] = []

	/// File icons for row rendering — NSWorkspace.icon(forFile:) hits disk per
	/// call, so results are cached by path (custom per-file icons are possible,
	/// so keying by extension would be wrong).
	@ObservationIgnored private let fileIconCache = NSCache<NSString, NSImage>()

	/// Downsampled previews for image-file rows (stack layers), cached by path.
	@ObservationIgnored private let fileThumbnailCache = NSCache<NSString, NSImage>()

	/// Referenced-set snapshot from the last orphan sweep — skips directory
	/// listings on persists that changed no image references.
	@ObservationIgnored private var lastSweptImageFileNames: Set<String>?

	/// Serial on purpose: PNG/TIFF thumbnails need a full-size decode, so
	/// parallel ones stack up tens of MB each and the heap keeps that peak.
	@ObservationIgnored private static let thumbnailQueue = DispatchQueue(label: "io.prapon.Phulcopy.thumbnails", qos: .utility)

	/// Pending debounced persist (see persistItems()).
	@ObservationIgnored private var persistTask: Task<Void, Never>?

	/// Serial so an older background save can never land after a newer one.
	@ObservationIgnored private static let persistQueue = DispatchQueue(label: "io.prapon.Phulcopy.persist", qos: .utility)

	/// nil keeps history in memory only for this session.
	@ObservationIgnored private var store: ClipboardHistoryStore?

	/// Off for the session when saved history could not be read: its images
	/// would look like orphans.
	@ObservationIgnored private var canSweepImages = true

	/// `isInert` (unit-test host) neither reads nor writes stored data and
	/// never polls the pasteboard.
	init(store: ClipboardHistoryStore? = .standard(), isInert: Bool = false) {
		self.store = isInert ? nil : store
		guard !isInert else { return }
		loadSavedItems()
		if !privateMode {
			startMonitoring()
		}
		observePrivateMode()
	}

	// MARK: - Polling

	private func startMonitoring() {
		guard timer == nil else { return }
		timer = Timer.scheduledTimer(withTimeInterval: AppConstants.Clipboard.pollingInterval, repeats: true) { [weak self] _ in
			// Scheduled on the main run loop, so it fires on the main thread.
			MainActor.assumeIsolated { self?.checkClipboard() }
		}
	}

	/// Stops the clipboard polling timer (e.g. while Private Mode is on).
	private func pauseMonitoring() {
		timer?.invalidate()
		timer = nil
	}

	/// Pauses/resumes polling in response to Private Mode toggling. On resume the
	/// pasteboard `changeCount` baseline is reset to the current value so anything
	/// copied during Private Mode is never retro-captured.
	private func observePrivateMode() {
		privateModeObserver = NotificationCenter.default.addObserver(
			forName: AppConstants.Notifications.privateModeChanged,
			object: nil,
			queue: .main
		) { [weak self] note in
			guard let enabled = note.userInfo?[AppConstants.Notifications.privateModeUserInfoKey] as? Bool else { return }
			MainActor.assumeIsolated { self?.handlePrivateModeChange(enabled: enabled) }
		}
	}

	private func handlePrivateModeChange(enabled: Bool) {
		if enabled {
			pauseMonitoring()
		} else {
			lastPasteboardChangeCount = NSPasteboard.general.changeCount
			startMonitoring()
		}
	}

	private func checkClipboard() {
		let pasteboard = NSPasteboard.general

		if pasteboard.changeCount != lastPasteboardChangeCount {
			lastPasteboardChangeCount = pasteboard.changeCount

			guard !Self.isSensitive(types: pasteboard.types ?? []) else { return }

			// Reference-first dispatch: files are captured as path references
			// (never rasterized), pasteboard image flavors keep their original
			// bytes, everything else falls back to plain text.
			let paths = clipboardFileURLs(from: pasteboard).map(\.path)

			if !paths.isEmpty {
				addClipboardFiles(paths: paths)
			} else if Self.containsImageFlavors(pasteboard),
				let image = clipboardImage(from: pasteboard)
			{
				addClipboardImage(image)
			} else if let string = pasteboard.string(forType: .string), !string.isEmpty {
				addClipboardItem(content: string)
			}
		}
	}

	// MARK: - Capture & Dedup

	/// True for copies marked (nspasteboard.org convention) as secret or
	/// short-lived, e.g. by password managers — these must never be stored.
	nonisolated static func isSensitive(types: [NSPasteboard.PasteboardType]) -> Bool {
		types.contains(.concealed) || types.contains(.transient)
	}

	private static func containsFileFlavors(_ pasteboard: NSPasteboard) -> Bool {
		guard let types = pasteboard.types else { return false }
		return types.contains(.fileURL) || types.contains(.legacyFilenames)
	}

	private static func containsImageFlavors(_ pasteboard: NSPasteboard) -> Bool {
		guard let types = pasteboard.types else { return false }
		return types.contains(.png) || types.contains(.tiff)
	}

	private func clipboardFileURLs(from pasteboard: NSPasteboard) -> [URL] {
		// Cheap exit for the common case (text/password copies): probing file
		// URLs via readObjects is not free, so only run it when file flavors exist.
		guard Self.containsFileFlavors(pasteboard) else { return [] }

		func fileURL(from value: String) -> URL? {
			let cleaned = value.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(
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

		let objects = pasteboard.readObjects(
			forClasses: [NSURL.self],
			options: [.urlReadingFileURLsOnly: true]
		) ?? []
		var urls = objects.compactMap { object -> URL? in
			guard let url = object as? URL, url.isFileURL else { return nil }
			return url
		}

		if urls.isEmpty {
			urls = pasteboard.pasteboardItems?.compactMap { item in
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

	/// Verbatim image capture: pasteboard bytes are stored as-is — no decode,
	/// no re-encode. Dimensions are read from the image header only.
	private struct CapturedImage {
		let data: Data
		let width: Int
		let height: Int
	}

	private func clipboardImage(from pasteboard: NSPasteboard) -> CapturedImage? {
		guard let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) else {
			return nil
		}
		let size = Self.imagePixelSize(of: data)
		return CapturedImage(data: data, width: size.width, height: size.height)
	}

	private static func imagePixelSize(of data: Data) -> (width: Int, height: Int) {
		if let source = CGImageSourceCreateWithData(data as CFData, nil),
			let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
			let width = properties[kCGImagePropertyPixelWidth] as? Int,
			let height = properties[kCGImagePropertyPixelHeight] as? Int
		{
			return (width, height)
		}
		// Fallback: decode just enough to read dimensions.
		if let bitmap = NSBitmapImageRep(data: data), bitmap.pixelsWide > 0 {
			return (bitmap.pixelsWide, bitmap.pixelsHigh)
		}
		return (0, 0)
	}

	private func addClipboardImage(_ image: CapturedImage) {
		// Duplicate against the most recent item only.
		if let first = clipboardItems.first,
			first.isImageItem,
			imageDataPayload(for: first) == image.data
		{
			return
		}

		// Persist the payload once on disk; inline bytes are only a fallback
		// when the store is unwritable (a capture is never lost).
		let fileName = ClipboardImageStore.write(image.data)
		let newItem = ClipboardItem(
			content: ClipboardItem.imageCaption(width: image.width, height: image.height),
			timestamp: Date(),
			imageData: fileName == nil ? image.data : nil,
			imageFileName: fileName
		)
		insert(newItem)
		// Warm the thumbnail now so the first popover open after a copy is free.
		requestThumbnail(for: newItem)
	}

	private func addClipboardFiles(paths: [String]) {
		guard !paths.isEmpty else { return }

		// Duplicate against the most recent item only.
		if clipboardItems.first?.filePaths == paths {
			return
		}

		let newItem = ClipboardItem(
			content: paths.joined(separator: "\n"),
			timestamp: Date(),
			filePaths: paths
		)
		insert(newItem)
	}

	private func addClipboardItem(content: String) {
		// Don't add duplicates. The image check prevents an image item's caption
		// (e.g. "Image 3024 x 1964") from swallowing a literal text copy of it.
		if let first = clipboardItems.first,
			!first.isImageItem,
			first.filePaths == nil,
			first.content == content
		{
			return
		}

		let newItem = ClipboardItem(content: content, timestamp: Date())
		insert(newItem)
	}

	/// Shared capture tail for all item kinds.
	///
	/// Private Mode: skip capturing new copies entirely.
	/// (lastPasteboardChangeCount is already advanced in checkClipboard(),
	///  so this content will not be retro-captured when Private Mode turns OFF.)
	private func insert(_ newItem: ClipboardItem) {
		guard !privateMode else { return }

		clipboardItems.insert(newItem, at: 0)

		activeItemId = newItem.id

		trimClipboardItems()

		// Every capture adds bytes (text/file items included), so enforcement
		// runs on all of them.
		enforceStorageLimit()

		persistItems()
	}

	private func trimClipboardItems() {
		if clipboardItems.count > rememberClippings {
			clipboardItems = Array(clipboardItems.prefix(rememberClippings))
		}
	}

	// MARK: - Image payload access

	/// Single read accessor for an item's image bytes — inline fallback first,
	/// then the on-disk store.
	func imageDataPayload(for item: ClipboardItem) -> Data? {
		item.imageData ?? item.imageFileName.flatMap(ClipboardImageStore.read(fileName:))
	}

	/// Decoded thumbnail for row rendering, cached by item id — downsampled to
	/// ~128px so the cache holds kilobytes per item, never the full-res bitmap.
	///
	/// Cache miss decodes OFF the main thread (synchronous row-path decode was
	/// the 6.5 s severe hang in profiling: first HEIF/PNG touch drags codec
	/// cold-init along). Returns nil on the first pass; the version bump in the
	/// decode completion re-renders the row with the cached thumbnail.
	func image(for item: ClipboardItem) -> NSImage? {
		_ = thumbnailVersions[item.id] // registers observation for the row
		if let cached = imageCache.object(forKey: item.id as NSUUID) {
			return cached
		}
		requestThumbnail(for: item)
		return nil
	}

	/// Decodes the item's payload into the thumbnail cache on `thumbnailQueue`.
	private func requestThumbnail(for item: ClipboardItem) {
		let id = item.id
		guard !pendingThumbnails.contains(id), !failedThumbnails.contains(id)
		else { return }
		pendingThumbnails.insert(id)

		Self.thumbnailQueue.async {
			let thumbnail = autoreleasepool { () -> NSImage? in
				let source: CGImageSource?
				if let data = item.imageData {
					source = CGImageSourceCreateWithData(data as CFData, Self.thumbnailSourceOptions)
				} else {
					// By URL, so the file's bytes are never loaded into the heap.
					source = item.imageFileName
						.flatMap(ClipboardImageStore.url(fileName:))
						.flatMap { CGImageSourceCreateWithURL($0 as CFURL, Self.thumbnailSourceOptions) }
				}
				return Self.downsampledThumbnail(from: source, maxPixelSize: 128)
			}
			DispatchQueue.main.async {
				self.pendingThumbnails.remove(id)
				if let thumbnail {
					self.imageCache.setObject(thumbnail, forKey: id as NSUUID)
					self.thumbnailVersions[id, default: 0] += 1
				} else {
					self.failedThumbnails.insert(id)
				}
			}
		}
	}

	/// Keeps ImageIO from caching the full-size decode behind a thumbnail.
	private nonisolated static var thumbnailSourceOptions: CFDictionary {
		[kCGImageSourceShouldCache: false] as CFDictionary
	}

	/// ImageIO thumbnail path: decodes downsampled (no full-pixel decode, EXIF
	/// orientation respected). Shared by row thumbnails and file-stack layers.
	private nonisolated static func downsampledThumbnail(
		from source: CGImageSource?,
		maxPixelSize: Int
	) -> NSImage? {
		let options: [CFString: Any] = [
			kCGImageSourceCreateThumbnailFromImageAlways: true,
			kCGImageSourceCreateThumbnailWithTransform: true,
			kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
		]
		guard let source,
			let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
		else { return nil }
		return NSImage(
			cgImage: cgImage,
			size: NSSize(width: cgImage.width, height: cgImage.height)
		)
	}

	/// File icon for row rendering, cached by path. Sized for the 44x34 file
	/// stack layer so it is never upscaled at draw time. Main-thread only,
	/// same contract as image(for:).
	func fileIcon(for path: String) -> NSImage {
		if let cached = fileIconCache.object(forKey: path as NSString) {
			return cached
		}
		let icon = NSWorkspace.shared.icon(forFile: path)
		icon.size = NSSize(width: 44, height: 44)
		fileIconCache.setObject(icon, forKey: path as NSString)
		return icon
	}

	/// Downsampled preview for image files, decoded once via ImageIO's
	/// thumbnail path (no full-pixel decode, EXIF orientation respected).
	/// Returns nil for non-image or missing files. Decodes off the main thread
	/// like image(for:) — same version-bump re-render contract.
	func fileThumbnail(for path: String) -> NSImage? {
		_ = pathThumbnailVersions[path] // registers observation for the row
		if let cached = fileThumbnailCache.object(forKey: path as NSString) {
			return cached
		}
		requestPathThumbnail(for: path)
		return nil
	}

	/// Decodes an image-file preview into the cache on `thumbnailQueue`.
	private func requestPathThumbnail(for path: String) {
		guard !pendingPathThumbnails.contains(path), !failedPathThumbnails.contains(path)
		else { return }
		pendingPathThumbnails.insert(path)

		Self.thumbnailQueue.async {
			let thumbnail = autoreleasepool {
				Self.downsampledThumbnail(
					from: CGImageSourceCreateWithURL(
						URL(fileURLWithPath: path) as CFURL, Self.thumbnailSourceOptions
					),
					maxPixelSize: 128
				)
			}
			DispatchQueue.main.async {
				self.pendingPathThumbnails.remove(path)
				if let thumbnail {
					self.fileThumbnailCache.setObject(thumbnail, forKey: path as NSString)
					self.pathThumbnailVersions[path, default: 0] += 1
				} else {
					self.failedPathThumbnails.insert(path)
				}
			}
		}
	}

	// MARK: - Copying & Favorites

	func copyToClipboard(_ item: ClipboardItem) {
		let pasteboard = NSPasteboard.general
		pasteboard.clearContents()
		if item.isImageItem, let data = imageDataPayload(for: item) {
			writeImageToPasteboard(data, onto: pasteboard)
		} else if let filePaths = item.filePaths {
			// Paste the real files (Finder semantics); the path string is a
			// compatibility extra for apps that only read text.
			let fileURLs = filePaths.map { NSURL(fileURLWithPath: $0) }
			pasteboard.writeObjects(fileURLs)
			pasteboard.setString(filePaths.joined(separator: "\n"), forType: .string)
		} else {
			pasteboard.setString(item.content, forType: .string)
		}
		lastPasteboardChangeCount = pasteboard.changeCount
		activeItemId = item.id
		persistActiveItemId()
	}

	/// Writes image bytes as-is (no re-encode). The counterpart flavor is
	/// supplied lazily via a data provider, so PNG <-> TIFF conversion happens
	/// only if a consumer actually requests it.
	private func writeImageToPasteboard(_ data: Data, onto pasteboard: NSPasteboard) {
		let pasteboardItem = NSPasteboardItem()

		if let format = Self.imageFormat(of: data) {
			pasteboardItem.setData(data, forType: format)
			let counterpart: NSPasteboard.PasteboardType = format == .png ? .tiff : .png
			let provider = LazyImageFlavorProvider(source: data)
			pasteboardItem.setDataProvider(provider, forTypes: [counterpart])
			retainFlavorProvider(provider)
		} else if let tiffData = NSImage(data: data)?.tiffRepresentation {
			// Unknown byte format — let NSImage interpret it once.
			pasteboardItem.setData(tiffData, forType: .tiff)
		}

		pasteboard.writeObjects([pasteboardItem])
	}

	private static func imageFormat(of data: Data) -> NSPasteboard.PasteboardType? {
		guard data.count >= 4 else { return nil }
		let magic = [UInt8](data.prefix(4))
		if magic == [0x89, 0x50, 0x4E, 0x47] { return .png }
		if magic == [0x49, 0x49, 0x2A, 0x00] || magic == [0x4D, 0x4D, 0x00, 0x2A] { return .tiff }
		return nil
	}

	private func retainFlavorProvider(_ provider: LazyImageFlavorProvider) {
		flavorProviders.append(provider)
		if flavorProviders.count > 5 {
			flavorProviders.removeFirst(flavorProviders.count - 5)
		}
	}

	/// Copies a generated password to the pasteboard AND saves it to Favorites.
	/// The pasteboard change is marked as already-seen so the polling monitor
	/// does NOT re-capture this string into clipboard history.
	///
	/// Generated passwords are stored in Favorites only (not in clipboardItems),
	/// and are saved unconditionally — even when Private Mode is ON — because
	/// generating + copying is an explicit user action.
	func copyGeneratedPassword(_ content: String) {
		let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }

		// 1) System pasteboard + suppress re-capture (mirrors copyToClipboard).
		let pasteboard = NSPasteboard.general
		pasteboard.clearContents()
		pasteboard.setString(trimmed, forType: .string)
		lastPasteboardChangeCount = pasteboard.changeCount

		// 2) Save to Favorites, dedup by content so a repeat copy doesn't duplicate.
		var didInsert = false
		if let existing = favoriteItems.first(where: { $0.content == trimmed }) {
			activeItemId = existing.id
		} else {
			let item = ClipboardItem(content: trimmed, timestamp: Date(), isFavorite: true)
			favoriteItems.insert(item, at: 0)
			activeItemId = item.id
			didInsert = true
		}

		if didInsert { persistItems() } else { persistActiveItemId() }
	}

	/// Copies a 2FA code without recording it anywhere: the change count is
	/// marked as seen so polling skips it, and the concealed flavor asks other
	/// clipboard managers (nspasteboard.org convention) to ignore it too.
	func copyOneTimeCode(_ code: String) {
		let pasteboard = NSPasteboard.general
		pasteboard.clearContents()
		let item = NSPasteboardItem()
		item.setString(code, forType: .string)
		item.setString("", forType: .concealed)
		pasteboard.writeObjects([item])
		lastPasteboardChangeCount = pasteboard.changeCount
	}

	func setActiveItem(_ item: ClipboardItem) {
		activeItemId = item.id
		persistActiveItemId()
	}

	func toggleFavorite(_ item: ClipboardItem) {
		if let index = clipboardItems.firstIndex(where: { $0.id == item.id }) {
			clipboardItems[index].isFavorite.toggle()

			if clipboardItems[index].isFavorite {
				favoriteItems.append(clipboardItems[index])
			} else {
				favoriteItems.removeAll { $0.id == item.id }
			}
		} else if let index = favoriteItems.firstIndex(where: { $0.id == item.id }) {
			favoriteItems[index].isFavorite.toggle()
			if !favoriteItems[index].isFavorite {
				favoriteItems.remove(at: index)
			}
		}

		persistItems()
	}

	func clearClipboard() {
		clipboardItems.removeAll()
		persistItems()
	}

	// MARK: - Persistence

	/// Full persist, debounced: bursts of captures coalesce into one encode+write
	/// (the per-copy synchronous persist was a recurring ~300 ms main-thread stall
	/// in profiling). Called from every mutation path.
	private func persistItems() {
		persistTask?.cancel()
		persistTask = Task { [weak self] in
			try? await Task.sleep(for: .seconds(1))
			guard !Task.isCancelled else { return }
			self?.persistDebounced()
		}
	}

	/// Debounced-path persist: snapshot on the main thread, then encode + write
	/// + sweep off it — the full-history encode could land mid-scroll after any
	/// mutation.
	private func persistDebounced() {
		guard let write = makePersistWork() else { return }
		Self.persistQueue.async { autoreleasepool(invoking: write) }
	}

	/// Snapshots the current state into a save that can run on any thread. The
	/// sweep is skipped unless both lists were written, since the old file
	/// would still reference the images.
	private func makePersistWork() -> (@Sendable () -> Void)? {
		guard let store else { return nil }
		persistActiveItemId()
		let items = clipboardItems
		let favorites = favoriteItems
		let cutoff = Date()
		let sweep = sweepOrphanImages()
		return {
			let savedItems = store.save(items, as: .clipboard)
			let savedFavorites = store.save(favorites, as: .favorites)
			if let sweep, savedItems, savedFavorites {
				ClipboardImageStore.sweep(keepingReferenced: sweep, writtenBefore: cutoff)
			}
		}
	}

	/// Immediate synchronous persist — init-time writes and app termination
	/// must not wait out the debounce window. Waits for queued saves first.
	private func persistItemsNow() {
		guard let write = makePersistWork() else { return }
		Self.persistQueue.sync(execute: write)
	}

	/// Flushes any pending debounced persist (call from applicationWillTerminate).
	func flushPersist() {
		persistTask?.cancel()
		persistTask = nil
		persistItemsNow()
	}

	/// Deletes stored image payloads no item references anymore. persistItems is
	/// the single mutation funnel, so this covers trim, delete, clear and
	/// un-favoriting. (Favorites share the item's id and file name.)
	///
	/// The referenced set is compared against the last sweep — text-only
	/// captures leave it unchanged, so no directory listing runs for them.
	/// Returns the set when a sweep is due, nil to skip.
	private func sweepOrphanImages() -> Set<String>? {
		guard canSweepImages else { return nil }
		var referenced = Set<String>()
		for item in clipboardItems + favoriteItems {
			if let fileName = item.imageFileName {
				referenced.insert(fileName)
			}
		}
		guard referenced != lastSweptImageFileNames else { return nil }
		lastSweptImageFileNames = referenced
		return referenced
	}

	// MARK: - Storage limit

	/// Total bytes held by image payloads: files in the store plus any inline
	/// fallback bytes still living in the history files.
	func usedImageStorageBytes() -> Int64 {
		var total = ClipboardImageStore.totalBytes()
		for item in clipboardItems + favoriteItems {
			if let data = item.imageData {
				total += Int64(data.count)
			}
		}
		return total
	}

	/// Per-category usage for the Settings breakdown. Image payloads are
	/// measured on disk; history and favorites are measured as their encoded
	/// JSON footprint. Categories sum to the capped overall usage.
	///
	/// Counts intentionally mirror byte semantics: a favorited text item
	/// contributes to both `textCount` and `favoritesCount`, just as its
	/// bytes contribute to both categories.
	func storageBreakdown() -> StorageBreakdown {
		var filesBytes: Int64 = 0
		var textBytes: Int64 = 0
		var filesCount = 0
		var textCount = 0
		for item in clipboardItems {
			if item.filePaths != nil {
				filesBytes += Self.encodedLength(of: item)
				filesCount += 1
			} else if !item.isImageItem {
				textBytes += Self.encodedLength(of: item)
				textCount += 1
			}
		}

		let favoritesBytes = Int64((try? Self.encoder.encode(favoriteItems))?.count ?? 0)

		// A favorited image lives in both arrays with the same id (and the
		// same on-disk file), so count distinct clippings once.
		let imageIds = Set((clipboardItems + favoriteItems).filter { $0.isImageItem }.map(\.id))

		return StorageBreakdown(
			imagesBytes: usedImageStorageBytes(),
			filesBytes: filesBytes,
			textBytes: textBytes,
			favoritesBytes: favoritesBytes,
			imagesCount: imageIds.count,
			filesCount: filesCount,
			textCount: textCount,
			favoritesCount: favoriteItems.count
		)
	}

	private static func encodedLength(of item: ClipboardItem) -> Int64 {
		Int64((try? encoder.encode(item))?.count ?? 0)
	}

	struct StorageBreakdown: Equatable {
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

	/// Called by Settings when the storage cap changes — re-runs enforcement
	/// (evicting newly-over-cap items) and persists the result.
	func applyStorageLimit() {
		if enforceStorageLimit() {
			persistItems()
		}
	}

	/// Evicts the oldest non-favorite items of any kind until overall usage
	/// (images + history + favorites) fits the cap. Favorites are protected —
	/// if they alone exceed the cap, nothing is evicted and the usage readout
	/// simply shows the excess. Callers persist, so the orphan sweep deletes
	/// any now-unreferenced image files.
	///
	/// Returns true when at least one item was evicted.
	@discardableResult
	private func enforceStorageLimit() -> Bool {
		let cap = Int64(maxStorageMB) * 1_000_000
		var used = storageBreakdown().usedBytes
		guard used > cap else { return false }

		// Oldest first: clipboardItems is newest-first.
		var evictIds = Set<UUID>()
		for item in clipboardItems.reversed() {
			guard used > cap else { break }
			guard !item.isFavorite else { continue }

			used -= footprint(of: item)
			evictIds.insert(item.id)
		}

		guard !evictIds.isEmpty else { return false }

		clipboardItems.removeAll { evictIds.contains($0.id) }
		if let activeId = activeItemId, evictIds.contains(activeId) {
			activeItemId = nil
		}
		return true
	}

	/// Bytes an item contributes to overall usage: stored image payload for
	/// image items, encoded JSON footprint for text/file items.
	private func footprint(of item: ClipboardItem) -> Int64 {
		if item.isImageItem {
			var bytes = item.imageFileName.map { ClipboardImageStore.fileSize(fileName: $0) } ?? 0
			if let data = item.imageData {
				bytes += Int64(data.count)
			}
			return bytes
		}
		return Self.encodedLength(of: item)
	}

	/// Cheap persist: writes only the active id. Use when only the highlighted row changed.
	private func persistActiveItemId() {
		guard store != nil else { return }
		if let activeId = activeItemId {
			UserDefaults.standard.set(activeId.uuidString, forKey: "activeItemId")
		} else {
			UserDefaults.standard.removeObject(forKey: "activeItemId")
		}
	}

	/// Reads one list, degrading the session when its data is unusable: no
	/// image sweep, and no saving at all if a save would destroy that data.
	private func loadList(_ list: ClipboardHistoryStore.List, from store: ClipboardHistoryStore) -> [ClipboardItem] {
		switch store.load(list) {
		case .loaded(let items):
			return items
		case .missing:
			return []
		case .unreadable:
			canSweepImages = false
			return []
		case .blocked:
			canSweepImages = false
			self.store = nil
			return []
		}
	}

	private func loadSavedItems() {
		if let store {
			clipboardItems = loadList(.clipboard, from: store)
			favoriteItems = loadList(.favorites, from: store)
		}
		if let activeIdString = UserDefaults.standard.string(forKey: "activeItemId"),
			let activeId = UUID(uuidString: activeIdString)
		{
			activeItemId = activeId
		}

		// Runs after everything is decoded (persistItems below also writes the
		// active id, which must already be loaded at that point).
		migrateInlineImagesToDisk()

		// Handles a cap lowered while the app was not running.
		if enforceStorageLimit() {
			persistItemsNow()
		}

		// Warm the visible window's thumbnails off the first-render path —
		// cold-launch HEIF/PNG decode on the main thread was the biggest hang
		// in profiling. Fixed window of 50 = the default display limit;
		// scroll-past items decode lazily via image(for:).
		for item in clipboardItems.prefix(AppConstants.Clipboard.defaultDisplayLimit) {
			if item.isImageItem {
				requestThumbnail(for: item)
			} else if let path = item.filePaths?.first {
				requestPathThumbnail(for: path)
			}
		}
	}

	/// One-time migration: moves inline image payloads (pre-disk-store builds)
	/// into ClipboardImageStore so saved history holds metadata only. Failed writes
	/// stay inline and retry on the next launch. Runs in init before any UI
	/// observes, so rows never see a half-migrated state.
	private func migrateInlineImagesToDisk() {
		var didMigrate = false

		for index in clipboardItems.indices {
			guard let data = clipboardItems[index].imageData,
				let fileName = ClipboardImageStore.write(data)
			else { continue }
			clipboardItems[index].imageFileName = fileName
			clipboardItems[index].imageData = nil
			didMigrate = true
		}

		for index in favoriteItems.indices {
			guard let data = favoriteItems[index].imageData,
				let fileName = ClipboardImageStore.write(data)
			else { continue }
			favoriteItems[index].imageFileName = fileName
			favoriteItems[index].imageData = nil
			didMigrate = true
		}

		if didMigrate { persistItemsNow() }
	}

	func deleteItem(_ item: ClipboardItem) {
		clipboardItems.removeAll { $0.id == item.id }
		favoriteItems.removeAll { $0.id == item.id }

		if activeItemId == item.id {
			activeItemId = nil
		}

		persistItems()
	}
}

nonisolated extension NSPasteboard.PasteboardType {
	static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
	static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
}

private nonisolated extension NSPasteboard.PasteboardType {
	/// Legacy Finder file-list flavor still written by some apps.
	static let legacyFilenames = NSPasteboard.PasteboardType("NSFilenamesPboardType")
}

/// Supplies the counterpart image flavor (PNG <-> TIFF) only when a paste
/// consumer actually reads it, keeping conversion cost off the click path.
private nonisolated final class LazyImageFlavorProvider: NSObject, NSPasteboardItemDataProvider {
	private let source: Data

	init(source: Data) {
		self.source = source
	}

	func pasteboard(
		_ pasteboard: NSPasteboard?,
		item: NSPasteboardItem,
		provideDataForType type: NSPasteboard.PasteboardType
	) {
		guard let converted = convertedData(for: type) else { return }
		item.setData(converted, forType: type)
	}

	private func convertedData(for type: NSPasteboard.PasteboardType) -> Data? {
		guard let image = NSImage(data: source) else { return nil }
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
