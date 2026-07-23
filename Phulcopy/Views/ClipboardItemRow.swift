//
//  ClipboardItemRow.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//

import Foundation
import SwiftUI

struct ClipboardItemRow: View {
    let item: ClipboardItem
    let index: Int
    let isActive: Bool

    @EnvironmentObject private var clipboardManager: ClipboardManager
    @State private var isHovered = false

    var body: some View {
        Button(action: { clipboardManager.copyToClipboard(item) }) {
            HStack(alignment: .top, spacing: 12) {
                // Active indicator (left border)
                RoundedRectangle(cornerRadius: 2)
                    .fill(isActive ? Color.accentColor : Color.clear)
                    .frame(width: 3)
                    .frame(maxHeight: .infinity)

                // Index number
                Text("\(index + 1)")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
                    .frame(width: 20, alignment: .leading)

                // Content
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayContent)
                        .font(.system(size: 13))
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundColor(.primary)

                    Text(item.timeAgo)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                // Action buttons
                HStack(spacing: 8) {
                    // Star button
                    Button(action: { clipboardManager.toggleFavorite(item) }) {
                        Image(
                            systemName: item.isFavorite ? "star.fill" : "star"
                        )
                        .font(.system(size: 14))
                        .foregroundColor(item.isFavorite ? .yellow : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .opacity(isHovered || item.isFavorite ? 1.0 : 0.3)
                    .help("Toggle favorite")

                    // Delete button
                    Button(action: { clipboardManager.deleteItem(item) }) {
                        Image(systemName: "trash")
                            .font(.system(size: 14))
                            .foregroundColor(.red)
                    }
                    .buttonStyle(.borderless)
                    .opacity(isHovered ? 1.0 : 0.3)
                    .help("Delete item")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isActive ? Color.accentColor.opacity(0.15) : (isHovered ? Color.accentColor.opacity(0.08) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help("Click to copy to clipboard")
    }
}

/// Only the render-relevant inputs participate in equality — `isHovered` is
/// transient `@State` keyed to the stable ForEach id and is intentionally excluded.
/// Unchanged rows return `true` so SwiftUI skips re-evaluating their body.
extension ClipboardItemRow: Equatable {
    static func == (lhs: ClipboardItemRow, rhs: ClipboardItemRow) -> Bool {
        lhs.item == rhs.item && lhs.index == rhs.index && lhs.isActive == rhs.isActive
    }
}
