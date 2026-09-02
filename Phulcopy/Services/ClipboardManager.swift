//
//  ClipboardManager.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//

import Observation
import SwiftUI
import UniformTypeIdentifiers

@Observable
final class ClipboardManager {
	var clipboardItems: [ClipboardItem] = []
	var favoriteItems: [ClipboardItem] = []
	var activeItemId: UUID? = nil

	@ObservationIgnored private var lastPasteboardChangeCount: Int = 0
	@ObservationIgnored private var timer: Timer?
	@ObservationIgnored private var lastPrivateMode: Bool = false
	@ObservationIgnored private var privateModeObserver: NSObjectProtocol?

	@ObservationIgnored @AppStorage(AppConstants.UserDefaultsKeys.rememberClippings) private var rememberClippings: Int = AppConstants.Clipboard.defaultStorageLimit
	@ObservationIgnored @AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false

	/// Shared coders — allocated once. All encode/decode happens on the main
	/// thread (timer + UI actions), so sharing a single instance is safe.
	@ObservationIgnored private static let encoder = JSONEncoder()
	@ObservationIgnored private static let decoder = JSONDecoder()

	init() {
		loadSavedItems()
		lastPrivateMode = privateMode
		if !privateMode {
			startMonitoring()
		}
		observePrivateMode()
	}

	private func startMonitoring() {
		guard timer == nil else { return }
		timer = Timer.scheduledTimer(withTimeInterval: AppConstants.Clipboard.pollingInterval, repeats: true) { [weak self] _ in
			self?.checkClipboard()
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
			guard let self,
			      let enabled = note.userInfo?[AppConstants.Notifications.privateModeUserInfoKey] as? Bool else { return }
			if enabled {
				self.pauseMonitoring()
			} else {
				self.lastPasteboardChangeCount = NSPasteboard.general.changeCount
				self.startMonitoring()
			}
		}
	}

	private func checkClipboard() {
		let pasteboard = NSPasteboard.general

		if pasteboard.changeCount != lastPasteboardChangeCount {
			lastPasteboardChangeCount = pasteboard.changeCount

			let fileURLs = clipboardFileURLs(from: pasteboard)
			let hasFileRepresentation = pasteboard.types?.contains(.fileURL) == true
				|| pasteboard.types?.contains(
					NSPasteboard.PasteboardType("NSFilenamesPboardType")
				) == true
			let nonImagePaths = fileURLs
				.filter { !isImageFile($0) }
				.map(\.path)

			if !nonImagePaths.isEmpty {
				addClipboardFiles(paths: nonImagePaths)
			} else if (!hasFileRepresentation || !fileURLs.isEmpty),
				let image = clipboardImage(from: pasteboard, fileURL: fileURLs.first)
			{
				addClipboardImage(image)
			} else if let string = pasteboard.string(forType: .string), !string.isEmpty {
				addClipboardItem(content: string)
			}
		}
	}

	private func clipboardFileURLs(from pasteboard: NSPasteboard) -> [URL] {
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
			let value = pasteboard.propertyList(forType: .fileURL) as? String,
			let url = fileURL(from: value)
		{
			urls = [url]
		}

		if urls.isEmpty,
			let paths = pasteboard.propertyList(
				forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")
			) as? [String]
		{
			urls = paths.map { URL(fileURLWithPath: $0) }
		}

		if urls.isEmpty,
			pasteboard.types?.contains(.fileURL) == true,
			let paths = pasteboard.string(forType: .string)
		{
			urls = paths
				.components(separatedBy: .newlines)
				.compactMap(fileURL(from:))
		}

		return urls
	}

	private func isImageFile(_ url: URL) -> Bool {
		// Some PDF metadata can be exposed as renderable image content. PDFs copied
		// from Finder must remain file clippings rather than rasterized previews.
		if url.pathExtension.caseInsensitiveCompare("pdf") == .orderedSame {
			return false
		}

		if let values = try? url.resourceValues(forKeys: [.contentTypeKey]),
			let contentType = values.contentType
		{
			if contentType.conforms(to: .pdf) { return false }
			return contentType.conforms(to: .image)
		}

		return UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
	}

	private func clipboardImage(
		from pasteboard: NSPasteboard,
		fileURL: URL? = nil
	) -> (data: Data, width: Int, height: Int)? {
		let sourceData = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
		let image = sourceData.flatMap(NSImage.init(data:))
			?? fileURL.flatMap { NSImage(contentsOf: $0) }
			?? NSImage(pasteboard: pasteboard)
		guard let image,
			let tiffData = image.tiffRepresentation,
			let bitmap = NSBitmapImageRep(data: tiffData),
			let pngData = bitmap.representation(using: .png, properties: [:])
		else { return nil }

		return (pngData, bitmap.pixelsWide, bitmap.pixelsHigh)
	}

	private func addClipboardImage(_ image: (data: Data, width: Int, height: Int)) {
		guard !privateMode else { return }

		if clipboardItems.first?.imageData == image.data {
			return
		}

		let newItem = ClipboardItem(
			content: "Image \(image.width) x \(image.height)",
			timestamp: Date(),
			imageData: image.data
		)
		clipboardItems.insert(newItem, at: 0)
		activeItemId = newItem.id
		trimClipboardItems()
		persistItems()
	}

	private func addClipboardFiles(paths: [String]) {
		guard !privateMode, !paths.isEmpty else { return }

		if clipboardItems.first?.filePaths == paths {
			return
		}

		let newItem = ClipboardItem(
			content: paths.joined(separator: "\n"),
			timestamp: Date(),
			filePaths: paths
		)
		clipboardItems.insert(newItem, at: 0)
		activeItemId = newItem.id
		trimClipboardItems()
		persistItems()
	}

	private func addClipboardItem(content: String) {
		// Private Mode: skip capturing new copies entirely.
		// (lastPasteboardChangeCount is already advanced in checkClipboard(),
		//  so this content will not be retro-captured when Private Mode turns OFF.)
		if privateMode {
			return
		}

		// Don't add duplicates
		if clipboardItems.first?.imageData == nil
			&& clipboardItems.first?.filePaths == nil
			&& clipboardItems.first?.content == content
		{
			return
		}

		let newItem = ClipboardItem(content: content, timestamp: Date())
		clipboardItems.insert(newItem, at: 0)

		// Mark the new item as active since it's the current clipboard content
		activeItemId = newItem.id

		trimClipboardItems()

		persistItems()
	}

	private func trimClipboardItems() {
		if clipboardItems.count > rememberClippings {
			clipboardItems = Array(clipboardItems.prefix(rememberClippings))
		}
	}

	func copyToClipboard(_ item: ClipboardItem) {
		let pasteboard = NSPasteboard.general
		pasteboard.clearContents()
		if let imageData = item.imageData {
			pasteboard.setData(imageData, forType: .png)
			if let tiffData = NSImage(data: imageData)?.tiffRepresentation {
				pasteboard.setData(tiffData, forType: .tiff)
			}
		} else if let filePaths = item.filePaths {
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

	/// Full persist: encodes both arrays AND the active id. Use when the arrays mutated.
	private func persistItems() {
		if let encoded = try? Self.encoder.encode(clipboardItems) {
			UserDefaults.standard.set(encoded, forKey: "clipboardItems")
		}
		if let encoded = try? Self.encoder.encode(favoriteItems) {
			UserDefaults.standard.set(encoded, forKey: "favoriteItems")
		}
		persistActiveItemId()
	}

	/// Cheap persist: writes only the active id. Use when only the highlighted row changed.
	private func persistActiveItemId() {
		if let activeId = activeItemId {
			UserDefaults.standard.set(activeId.uuidString, forKey: "activeItemId")
		} else {
			UserDefaults.standard.removeObject(forKey: "activeItemId")
		}
	}

	private func loadSavedItems() {
		if let data = UserDefaults.standard.data(forKey: "clipboardItems"),
			let items = try? Self.decoder.decode([ClipboardItem].self, from: data)
		{
			clipboardItems = items
		}
		if let data = UserDefaults.standard.data(forKey: "favoriteItems"),
			let items = try? Self.decoder.decode([ClipboardItem].self, from: data)
		{
			favoriteItems = items
		}
		// Load active item ID
		if let activeIdString = UserDefaults.standard.string(forKey: "activeItemId"),
			let activeId = UUID(uuidString: activeIdString)
		{
			activeItemId = activeId
		}
	}

	func deleteItem(_ item: ClipboardItem) {
		clipboardItems.removeAll { $0.id == item.id } // remove from clipboard
		favoriteItems.removeAll { $0.id == item.id } // remove from favorites

		// Clear active item if it was deleted
		if activeItemId == item.id {
			activeItemId = nil
		}

		persistItems()
	}
}
