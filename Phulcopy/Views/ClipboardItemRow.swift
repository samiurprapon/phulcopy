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
  /// Updated when the window opens (and periodically while visible) so `timeAgo` refreshes.
  let referenceDate: Date
  /// Moves the keyboard selection to this row, so clicks and keys share one selection.
  let onSelect: () -> Void
  @Environment(ClipboardManager.self) private var clipboardManager
  // Read here, not passed in: a change must re-render rows that `.equatable()` would skip.
  @AppStorage(AppConstants.UserDefaultsKeys.showFullClipboardContent) private var showFullContent = false
  @State private var isHovered = false
  @Environment(\.themeAccent) private var accent

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Button(action: {
        onSelect()
        guard clipboardManager.copyToClipboard(item) else { return }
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
            // Check the item, not the image: a placeholder keeps the row height
            // fixed while the thumbnail decodes.
            if item.isImageItem {
              HStack(spacing: 8) {
                Group {
                  if let image = clipboardManager.image(for: item) {
                    Image(nsImage: image)
                      .resizable()
                      .scaledToFit()
                  } else {
                    Color.clear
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
            } else if let filePaths = item.filePaths, let firstPath = filePaths.first {
              HStack(spacing: 8) {
                FileStackView(paths: filePaths)

                VStack(alignment: .leading, spacing: 2) {
                  Text((firstPath as NSString).lastPathComponent)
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

            Text(item.timeAgo(relativeTo: referenceDate))
              .appFont(.meta)
              .foregroundStyle(Color.secondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help("Click to copy to clipboard")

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
    .onHover { hovering in
      isHovered = hovering
    }
  }
}

/// Lets SwiftUI skip unchanged rows. A new input that affects rendering must be
/// compared here, or the row won't update.
extension ClipboardItemRow: Equatable {
  static func == (lhs: ClipboardItemRow, rhs: ClipboardItemRow) -> Bool {
    lhs.item == rhs.item
      && lhs.index == rhs.index
      && lhs.isActive == rhs.isActive
      && lhs.pasteAfterCopy == rhs.pasteAfterCopy
      && lhs.referenceDate == rhs.referenceDate
  }
}

/// Overlapping previews with the first file on top.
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
