//
//  ClipboardItem.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//
import SwiftUI

nonisolated struct ClipboardItem: Identifiable, Codable, Equatable {
	var id = UUID()
	let content: String
	let timestamp: Date
	var isFavorite: Bool = false
	/// Inline image bytes — only used as a fallback when the on-disk store is
	/// unwritable. Preferred storage is `imageFileName`.
	var imageData: Data?
	var imageFileName: String?
	let filePaths: [String]?

	/// True when the item carries an image payload (inline or disk-backed).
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
		self.imageFileName = imageFileName
		self.filePaths = filePaths
	}

	/// Identity + favorite state is sufficient: every other field is immutable
	/// after init, and `toggleFavorite` mutates `isFavorite` in place in both
	/// arrays. Avoids comparing multi-megabyte `imageData` byte-by-byte during
	/// SwiftUI row diffing.
	static func == (lhs: Self, rhs: Self) -> Bool {
		lhs.id == rhs.id && lhs.isFavorite == rhs.isFavorite
	}

	/// Caption for captured image items, e.g. "Image 3024 x 1964".
	static func imageCaption(width: Int, height: Int) -> String {
		String(format: AppConstants.Clipboard.imageTitleFormat, width, height)
	}

	var displayContent: String {
		let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.count > AppConstants.Clipboard.maxDisplayLength {
			return String(trimmed.prefix(AppConstants.Clipboard.maxDisplayLength)) + "..."
		}
		return trimmed
	}

	/// Shared formatter — `RelativeDateTimeFormatter` is expensive to construct,
	/// so one main-actor instance serves every row render.
	@MainActor private static let relativeFormatter: RelativeDateTimeFormatter = {
		let formatter = RelativeDateTimeFormatter()
		formatter.unitsStyle = .abbreviated
		return formatter
	}()

	@MainActor var timeAgo: String {
		Self.relativeFormatter.localizedString(for: timestamp, relativeTo: Date())
	}
}
