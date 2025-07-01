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

	var displayContent: String {
		let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.count > 60 {
			return String(trimmed.prefix(60)) + "..."
		}
		return trimmed
	}

	var timeAgo: String {
		let formatter = RelativeDateTimeFormatter()
		formatter.unitsStyle = .abbreviated
		return formatter.localizedString(for: timestamp, relativeTo: Date())
	}
}
