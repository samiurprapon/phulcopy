/*
 StoreIsolatingTestCase.swift
 Phulcopy

 Shared harness for stateful suites: moves the real image store aside,
 snapshots/restores UserDefaults, and pauses the host app's live manager.
*/

import XCTest
@testable import Phulcopy

/// Base class for tests that touch `ClipboardImageStore` or `ClipboardManager`.
///
/// Hosted tests run inside the app's sandbox container — the same
/// Application Support/Phulcopy/Images directory and UserDefaults as the
/// developer's real app data. Without isolation, the app code's own orphan
/// sweep (run by `flushPersist()` and init-time eviction with only the test's
/// synthetic items as the referenced set) would delete real captured images.
class StoreIsolatingTestCase: XCTestCase {

	private var imagesDir: URL!
	private var backupDir: URL!
	private var savedDefaults: [String: Any?] = [:]

	/// Keys the manager reads at init or mutates during tests.
	private static let observedKeys = [
		"clipboardItems",
		"favoriteItems",
		"activeItemId",
		AppConstants.UserDefaultsKeys.rememberClippings,
		AppConstants.UserDefaultsKeys.privateMode,
		AppConstants.UserDefaultsKeys.maxStorageMB,
	]

	override func setUp() {
		super.setUp()

		let appSupport = FileManager.default.urls(
			for: .applicationSupportDirectory,
			in: .userDomainMask
		)[0]
		imagesDir = appSupport.appendingPathComponent("Phulcopy/Images", isDirectory: true)
		backupDir = appSupport.appendingPathComponent("Phulcopy/ImagesTestBackup", isDirectory: true)
		setAsideImagesDirectory()

		for key in Self.observedKeys {
			savedDefaults[key] = UserDefaults.standard.object(forKey: key)
		}

		UserDefaults.standard.removeObject(forKey: "clipboardItems")
		UserDefaults.standard.removeObject(forKey: "favoriteItems")
		UserDefaults.standard.removeObject(forKey: "activeItemId")
		// Private Mode on: the test manager never starts pasteboard polling,
		// and a 1 TB cap keeps pre-existing bytes from ever triggering eviction
		// in tests that did not opt into one.
		UserDefaults.standard.set(true, forKey: AppConstants.UserDefaultsKeys.privateMode)
		UserDefaults.standard.set(1_000_000, forKey: AppConstants.UserDefaultsKeys.maxStorageMB)

		pauseHostAppManager()
	}

	override func tearDown() {
		for (key, value) in savedDefaults {
			if let value {
				UserDefaults.standard.set(value, forKey: key)
			} else {
				UserDefaults.standard.removeObject(forKey: key)
			}
		}
		restoreImagesDirectory()
		super.tearDown()
	}

	// MARK: - Image directory isolation

	/// Moves the real Images directory aside and starts each test with a fresh
	/// empty one. Recovers a leftover backup from a crashed prior run first.
	private func setAsideImagesDirectory() {
		let fm = FileManager.default
		if fm.fileExists(atPath: backupDir.path) {
			if fm.fileExists(atPath: imagesDir.path) {
				try? fm.removeItem(at: imagesDir)
			}
			try? fm.moveItem(at: backupDir, to: imagesDir)
		}
		if fm.fileExists(atPath: imagesDir.path) {
			try? fm.moveItem(at: imagesDir, to: backupDir)
		}
		try? fm.createDirectory(at: imagesDir, withIntermediateDirectories: true)
	}

	private func restoreImagesDirectory() {
		let fm = FileManager.default
		if fm.fileExists(atPath: imagesDir.path) {
			try? fm.removeItem(at: imagesDir)
		}
		if fm.fileExists(atPath: backupDir.path) {
			try? fm.moveItem(at: backupDir, to: imagesDir)
		}
	}

	// MARK: - Host app quarantine

	/// The TEST_HOST app creates a live ClipboardManager at launch that polls
	/// the real pasteboard and debounces a persist. Pausing it via the app's
	/// own notification keeps test pasteboard writes out of the host's state
	/// and its persist from clobbering restored defaults.
	private func pauseHostAppManager() {
		NotificationCenter.default.post(
			name: AppConstants.Notifications.privateModeChanged,
			object: nil,
			userInfo: [AppConstants.Notifications.privateModeUserInfoKey: true]
		)
	}

	// MARK: - Fixtures

	var encoder: JSONEncoder { JSONEncoder() }
	var decoder: JSONDecoder { JSONDecoder() }

	@MainActor
	func makeManager() -> ClipboardManager {
		ClipboardManager()
	}

	/// Seeds UserDefaults exactly the way the app persists: JSON-encoded arrays.
	@MainActor
	func seed(
		_ items: [ClipboardItem],
		favorites: [ClipboardItem] = [],
		active: UUID? = nil
	) {
		if let data = try? encoder.encode(items) {
			UserDefaults.standard.set(data, forKey: "clipboardItems")
		}
		if let data = try? encoder.encode(favorites) {
			UserDefaults.standard.set(data, forKey: "favoriteItems")
		}
		UserDefaults.standard.set(active?.uuidString, forKey: "activeItemId")
	}

	@MainActor
	func savedClipboardItems() throws -> [ClipboardItem] {
		let data = try XCTUnwrap(UserDefaults.standard.data(forKey: "clipboardItems"))
		return try decoder.decode([ClipboardItem].self, from: data)
	}

	@MainActor
	func savedFavoriteItems() throws -> [ClipboardItem] {
		let data = try XCTUnwrap(UserDefaults.standard.data(forKey: "favoriteItems"))
		return try decoder.decode([ClipboardItem].self, from: data)
	}

	@MainActor
	func textItem(_ content: String, favorite: Bool = false) -> ClipboardItem {
		ClipboardItem(content: content, timestamp: Date(), isFavorite: favorite)
	}
}
