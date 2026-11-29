/*
 ClipboardHistoryStore.swift
 Phulcopy

 Persists clipboard history and favorites as JSON files; migrates them out of UserDefaults.
*/

import Foundation

/// File-backed because UserDefaults keeps every value in memory for the whole
/// process lifetime, on top of the decoded items.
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
		/// Data exists, is unusable and could not be set aside — saving would
		/// destroy it.
		case blocked
	}

	private static let writeChunkSize = 256 * 1024
	private static let staleTemporaryAge: TimeInterval = 3600

	let directory: URL
	/// Unsafe only because `UserDefaults` is not marked `Sendable`; it is
	/// documented as thread-safe.
	nonisolated(unsafe) let legacyDefaults: UserDefaults

	init(directory: URL, legacyDefaults: UserDefaults = .standard) {
		self.directory = directory
		self.legacyDefaults = legacyDefaults
	}

	/// Store in Application Support; nil when that folder cannot be located.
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
		let hasFile = FileManager.default.fileExists(atPath: url.path)
		var items: [ClipboardItem] = []
		if hasFile {
			guard let saved = decodeFile(at: url) else {
				return setAside(url) ? .unreadable : .blocked
			}
			items = saved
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

	private func setAside(_ url: URL) -> Bool {
		let backup = directory.appendingPathComponent(
			"\(url.deletingPathExtension().lastPathComponent)-unreadable-\(UUID().uuidString).json"
		)
		return (try? FileManager.default.moveItem(at: url, to: backup)) != nil
	}

	// MARK: - Save

	/// Returns false when nothing was written; the previous file stays intact.
	@discardableResult
	func save(_ items: [ClipboardItem], as list: List) -> Bool {
		let manager = FileManager.default
		let url = fileURL(for: list)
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
				try write(items, to: temporary)
				// Atomic replace, so a crash leaves either the old or the new file.
				guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
			} catch {
				try? manager.removeItem(at: temporary)
				throw error
			}
			return true
		} catch {
			return false
		}
	}

	/// Encodes item by item: one buffer for the whole history would stay on the
	/// heap after the save, several times the size of the history itself.
	private func write(_ items: [ClipboardItem], to url: URL) throws {
		guard FileManager.default.createFile(
			atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]
		) else { throw CocoaError(.fileWriteUnknown) }
		let handle = try FileHandle(forWritingTo: url)
		defer { try? handle.close() }

		let encoder = JSONEncoder()
		var buffer = Data("[".utf8)
		for (index, item) in items.enumerated() {
			try autoreleasepool {
				if index > 0 { buffer.append(UInt8(ascii: ",")) }
				buffer.append(try encoder.encode(item))
				if buffer.count >= Self.writeChunkSize {
					try handle.write(contentsOf: buffer)
					buffer = Data()
				}
			}
		}
		buffer.append(UInt8(ascii: "]"))
		try handle.write(contentsOf: buffer)
		try handle.synchronize()
	}

	/// Leftovers from a crash mid-save hold clippings. The age limit spares a
	/// save another instance has in progress.
	private func removeStaleTemporaryFiles() {
		let manager = FileManager.default
		let files = (try? manager.contentsOfDirectory(
			at: directory, includingPropertiesForKeys: [.contentModificationDateKey]
		)) ?? []
		for file in files where file.pathExtension == "tmp" {
			guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
			      modified.timeIntervalSinceNow < -Self.staleTemporaryAge else { continue }
			try? manager.removeItem(at: file)
		}
	}
}
