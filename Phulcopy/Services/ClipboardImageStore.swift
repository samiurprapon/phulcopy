//
//  ClipboardImageStore.swift
//  Phulcopy
//
//  Persists captured image payloads as individual files under
//  Application Support/Phulcopy/Images so UserDefaults holds metadata only.
//
//  Created by Samiur Prapon on 2/9/26.
//

import Foundation

/// Called from the main thread and from background queues.
nonisolated enum ClipboardImageStore {
	/// Base directory for stored image payloads. Created on demand.
	static func directory() -> URL? {
		directoryURL(create: true)
	}

	private static func directoryURL(create: Bool) -> URL? {
		guard let base = FileManager.default.urls(
			for: .applicationSupportDirectory,
			in: .userDomainMask
		).first else { return nil }

		let dir = base.appendingPathComponent("Phulcopy/Images", isDirectory: true)
		guard create else { return dir }
		do {
			try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
			return dir
		} catch {
			return nil
		}
	}

	/// Writes image bytes to `<uuid>.png`. Returns the file name, or nil on failure.
	static func write(_ data: Data) -> String? {
		guard let dir = directory() else { return nil }

		let fileName = UUID().uuidString + ".png"
		do {
			try data.write(to: dir.appendingPathComponent(fileName), options: .atomic)
			return fileName
		} catch {
			return nil
		}
	}

	/// Location of a stored payload; the file may not exist.
	static func url(fileName: String) -> URL? {
		directoryURL(create: false)?.appendingPathComponent(fileName)
	}

	/// Reads stored image bytes, or nil if the file is missing/unreadable.
	static func read(fileName: String) -> Data? {
		guard let dir = directory() else { return nil }
		return try? Data(contentsOf: dir.appendingPathComponent(fileName))
	}

	/// Size of one stored payload in bytes (0 when missing).
	static func fileSize(fileName: String) -> Int64 {
		guard let dir = directoryURL(create: false) else { return 0 }
		let url = dir.appendingPathComponent(fileName)
		let values = try? url.resourceValues(forKeys: [.fileSizeKey])
		return Int64(values?.fileSize ?? 0)
	}

	/// Total bytes used by stored payloads. Read-only: never creates the
	/// directory. Returns 0 when it does not exist yet.
	static func totalBytes() -> Int64 {
		guard let dir = directoryURL(create: false),
			let contents = try? FileManager.default.contentsOfDirectory(
				at: dir,
				includingPropertiesForKeys: [.fileSizeKey]
			)
		else { return 0 }

		var total: Int64 = 0
		for url in contents {
			total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
		}
		return total
	}

	/// Removes stored payloads that no clipboard/favorite item references
	/// anymore. Files written at or after `cutoff` (when `referenced` was
	/// captured) are kept: the snapshot cannot know about them.
	static func sweep(keepingReferenced referenced: Set<String>, writtenBefore cutoff: Date) {
		guard let dir = directory(),
			let contents = try? FileManager.default.contentsOfDirectory(
				at: dir,
				includingPropertiesForKeys: [.contentModificationDateKey]
			)
		else { return }

		for url in contents where isOrphan(url, referenced: referenced, cutoff: cutoff) {
			try? FileManager.default.removeItem(at: url)
		}
	}

	/// A payload whose date cannot be read is never treated as an orphan.
	static func isOrphan(_ url: URL, referenced: Set<String>, cutoff: Date) -> Bool {
		guard !referenced.contains(url.lastPathComponent),
			let written = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
		else { return false }
		return written < cutoff
	}
}
