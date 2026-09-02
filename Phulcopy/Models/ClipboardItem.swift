//
//  ClipboardItem.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//
import SwiftUI

struct ClipboardItem: Identifiable, Codable, Equatable {
	var id = UUID()
	let content: String
	let timestamp: Date
	var isFavorite: Bool = false
	let imageData: Data?
	let filePaths: [String]?

	init(
		content: String,
		timestamp: Date,
		isFavorite: Bool = false,
		imageData: Data? = nil,
		filePaths: [String]? = nil
	) {
		self.content = content
		self.timestamp = timestamp
		self.isFavorite = isFavorite
		self.imageData = imageData
		self.filePaths = filePaths
	}

	var displayContent: String {
		let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.count > AppConstants.Clipboard.maxDisplayLength {
			return String(trimmed.prefix(AppConstants.Clipboard.maxDisplayLength)) + "..."
		}
		return trimmed
	}

	/// Shared formatter — `RelativeDateTimeFormatter` is expensive to construct
	/// and thread-safe for formatting, so one instance serves every row render.
	private static let relativeFormatter: RelativeDateTimeFormatter = {
		let formatter = RelativeDateTimeFormatter()
		formatter.unitsStyle = .abbreviated
		return formatter
	}()

	var timeAgo: String {
		Self.relativeFormatter.localizedString(for: timestamp, relativeTo: Date())
	}
}
