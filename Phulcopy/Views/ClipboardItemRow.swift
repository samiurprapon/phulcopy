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

    @Environment(ClipboardManager.self) private var clipboardManager
    @Environment(VaultManager.self) private var vaultManager
    // Read directly so toggling re-renders rows even past `.equatable()`
    // (DynamicProperty changes invalidate the row's own view node).
    @AppStorage(AppConstants.UserDefaultsKeys.showFullClipboardContent) private var showFullContent = false
    @State private var isHovered = false

    var body: some View {
        Button(action: { clipboardManager.copyToClipboard(item) }) {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(isActive ? Color.accentColor : Color.clear)
                    .frame(width: 3)
                    .frame(maxHeight: .infinity)

                Text("\(index + 1)")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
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
                                .font(.system(size: 13))
                                .lineLimit(2)
                                .foregroundColor(.primary)
                        }
                    } else if let filePaths = item.filePaths {
                        HStack(spacing: 8) {
                            FileStackView(paths: filePaths)

                            VStack(alignment: .leading, spacing: 2) {
                                Text((filePaths[0] as NSString).lastPathComponent)
                                    .font(.system(size: 13))
                                    .lineLimit(1)
                                    .foregroundColor(.primary)

                                if filePaths.count > 1 {
                                    Text("\(filePaths.count) files")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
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
                        .font(.system(size: 13))
                        .lineLimit(showFullContent ? nil : 3)
                        .foregroundColor(.primary)
                    }

                    Text(item.timeAgo)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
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

                    // Text-only: the vault stores strings, so the shield hides
                    // for image/file clippings.
                    if !item.isImageItem && item.filePaths == nil {
                        Button {
                            Task {
                                // Vault insert first; only then drop the clipping.
                                if await vaultManager.moveToVault(item) {
                                    clipboardManager.deleteItem(item)
                                }
                            }
                        } label: {
                            Image(systemName: "lock.shield")
                                .font(.system(size: 14))
                                .foregroundColor(.purple)
                        }
                        .buttonStyle(.borderless)
                        .opacity(isHovered ? 1.0 : 0.3)
                        .help("Move to vault")
                    }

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
