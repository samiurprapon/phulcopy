//
//  ClipboardManager.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//

import SwiftUI

class ClipboardManager: ObservableObject {
	@Published var clipboardItems: [ClipboardItem] = []
	@Published var favoriteItems: [ClipboardItem] = []

	private var lastPasteboardChangeCount: Int = 0
	private var timer: Timer?

	@AppStorage(AppConstants.UserDefaultsKeys.rememberClippings) private var rememberClippings: Int = AppConstants.Clipboard.defaultStorageLimit

	init() {
		startMonitoring()
		loadSavedItems()
	}

	private func startMonitoring() {
		timer = Timer.scheduledTimer(withTimeInterval: AppConstants.Clipboard.pollingInterval, repeats: true) { _ in
			self.checkClipboard()
		}
	}

	private func checkClipboard() {
		let pasteboard = NSPasteboard.general

		if pasteboard.changeCount != lastPasteboardChangeCount {
			lastPasteboardChangeCount = pasteboard.changeCount

			if let string = pasteboard.string(forType: .string), !string.isEmpty {
				addClipboardItem(content: string)
			}
		}
	}

	private func addClipboardItem(content: String) {
		// Don't add duplicates
		if clipboardItems.first?.content == content {
			return
		}

		let newItem = ClipboardItem(content: content, timestamp: Date())
		clipboardItems.insert(newItem, at: 0)

		// Limit the number of items
		if clipboardItems.count > rememberClippings {
			clipboardItems = Array(clipboardItems.prefix(rememberClippings))
		}

		saveItems()
	}

	func copyToClipboard(_ item: ClipboardItem) {
		let pasteboard = NSPasteboard.general
		pasteboard.clearContents()
		pasteboard.setString(item.content, forType: .string)
		lastPasteboardChangeCount = pasteboard.changeCount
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

		saveItems()
	}

	func clearClipboard() {
		clipboardItems.removeAll()
		saveItems()
	}

	private func saveItems() {
		if let encoded = try? JSONEncoder().encode(clipboardItems) {
			UserDefaults.standard.set(encoded, forKey: "clipboardItems")
		}
		if let encoded = try? JSONEncoder().encode(favoriteItems) {
			UserDefaults.standard.set(encoded, forKey: "favoriteItems")
		}
	}

	private func loadSavedItems() {
		if let data = UserDefaults.standard.data(forKey: "clipboardItems"),
			let items = try? JSONDecoder().decode([ClipboardItem].self, from: data)
		{
			clipboardItems = items
		}
		if let data = UserDefaults.standard.data(forKey: "favoriteItems"),
			let items = try? JSONDecoder().decode([ClipboardItem].self, from: data)
		{
			favoriteItems = items
		}
	}

	func deleteItem(_ item: ClipboardItem) {
		clipboardItems.removeAll { $0.id == item.id } // remove from clipboard
		favoriteItems.removeAll { $0.id == item.id } // remove from favorites
		saveItems()
	}
}
