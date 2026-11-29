/*
 ClipboardItemRow.swift
 Phulcopy

 Created by Samiur Prapon on 31/5/25.
*/

import AppKit
import SwiftUI

struct ClipboardItemRow: View {
    let item: ClipboardItem
    let index: Int
    let isActive: Bool
    let pasteAfterCopy: Bool
    /// Moves the shared selection to this row so a click visibly selects it
    /// (single selection source, same as keyboard navigation).
    let onSelect: () -> Void
    @Environment(ClipboardManager.self) private var clipboardManager
    // Read directly so toggling re-renders rows even past `.equatable()`
    // (DynamicProperty changes invalidate the row's own view node).
    @AppStorage(AppConstants.UserDefaultsKeys.showFullClipboardContent) private var showFullContent = false
    @State private var isHovered = false
    @Environment(\.themeAccent) private var accent

    var body: some View {
        Button(action: {
            onSelect()
            clipboardManager.copyToClipboard(item)
            if pasteAfterCopy {
                NotificationCenter.default.post(
                    name: AppConstants.Notifications.pasteToPreviousApplication,
                    object: nil
                )
            }
        }) {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(isActive ? accent : Color.clear)
                    .frame(width: 3)
                    .frame(maxHeight: .infinity)

                Text("\(index + 1)")
                    .appFont(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.secondary)
                    .frame(width: 20, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    // Branch on the item kind, not the nil-able image — the
                    // placeholder reserves the exact 64×48 frame while the
                    // thumbnail decodes, so row height never changes mid-scroll.
                    if item.isImageItem {
                        HStack(spacing: 8) {
                            Group {
                                if let image = clipboardManager.image(for: item) {
                                    Image(nsImage: image)
                                        .resizable()
                                        .scaledToFit()
                                } else {
                                    Color.clear // background modifier supplies the tint
                                }
                            }
                            .frame(width: 64, height: 48)
                            .background(Color.black.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 4))

                            Text(item.displayContent)
                                .appFont(.body)
                                .lineLimit(2)
                                .foregroundStyle(Color.primary)
                        }
                    } else if let filePaths = item.filePaths {
                        HStack(spacing: 8) {
                            FileStackView(paths: filePaths)

                            VStack(alignment: .leading, spacing: 2) {
                                Text((filePaths[0] as NSString).lastPathComponent)
                                    .appFont(.body)
                                    .lineLimit(1)
                                    .foregroundStyle(Color.primary)

                                if filePaths.count > 1 {
                                    Text("\(filePaths.count) files")
                                        .appFont(.meta)
                                        .foregroundStyle(Color.secondary)
                                }
                            }
                        }
                        .help(filePaths.joined(separator: "\n"))
                    } else {
                        Text(
                            showFullContent
                                ? item.content.trimmingCharacters(in: .whitespacesAndNewlines)
                                : item.displayContent
                        )
                        .appFont(.body)
                        .lineLimit(showFullContent ? nil : 3)
                        .foregroundStyle(Color.primary)
                    }

                    Text(item.timeAgo)
                        .appFont(.meta)
                        .foregroundStyle(Color.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button(action: { clipboardManager.toggleFavorite(item) }) {
                        Image(
                            systemName: item.isFavorite ? "star.fill" : "star"
                        )
                        .appFont(.iconButton)
                        .foregroundStyle(item.isFavorite ? Theme.favorite : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .opacity(isHovered || item.isFavorite ? 1.0 : 0.3)
                    .help("Toggle favorite")

                    Button(action: { clipboardManager.deleteItem(item) }) {
                        Image(systemName: "trash")
                            .appFont(.iconButton)
                            .foregroundStyle(Theme.danger)
                    }
                    .buttonStyle(.borderless)
                    .opacity(isHovered ? 1.0 : 0.3)
                    .help("Delete item")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.medium)
                    .fill(Theme.rowFill(accent: accent, isActive: isActive, isHovered: isHovered))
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
        lhs.item == rhs.item
            && lhs.index == rhs.index
            && lhs.isActive == rhs.isActive
            && lhs.pasteAfterCopy == rhs.pasteAfterCopy
    }
}

/// Overlapping layers — first file on top, deeper files peeking up-left.
/// Image files show a content thumbnail, others their type icon.
private struct FileStackView: View {
    static let maxLayers = 5

    let paths: [String]
    @Environment(ClipboardManager.self) private var clipboardManager

    var body: some View {
        ZStack {
            ForEach(Array(paths.prefix(Self.maxLayers).enumerated()), id: \.offset) { index, path in
                layer(for: path)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 44, height: 34)
                    .background(Color.black.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
                    .offset(x: CGFloat(index) * -3, y: CGFloat(index) * -3)
                    .zIndex(Double(-index))
            }
        }
    }

    private func layer(for path: String) -> Image {
        if let thumbnail = clipboardManager.fileThumbnail(for: path) {
            return Image(nsImage: thumbnail)
        }
        return Image(nsImage: clipboardManager.fileIcon(for: path))
    }
}
