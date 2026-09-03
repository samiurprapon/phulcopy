//
//  VaultItemRow.swift
//  Phulcopy
//
//  Vault item row component
//

import SwiftUI

struct VaultItemRow: View {
	let item: VaultItem
	@Environment(VaultManager.self) private var vaultManager
	@Environment(ClipboardManager.self) private var clipboardManager
	@State private var isHovered = false
	@State private var showingDeleteConfirmation = false

	var body: some View {
		HStack(alignment: .top, spacing: 12) {
			// Type icon
			Image(systemName: item.itemType.icon)
				.font(.system(size: 14))
				.foregroundColor(.accentColor)
				.frame(width: 20)

			// Content
			VStack(alignment: .leading, spacing: 4) {
				Text(item.displayContent)
					.font(.system(size: 13))
					.lineLimit(3)
					.frame(maxWidth: .infinity, alignment: .leading)
					.foregroundColor(.primary)

				HStack(spacing: 4) {
					Text(item.addedToVaultTimeAgo)
						.font(.caption2)
						.foregroundColor(.secondary)

					if item.isEncrypted {
						Image(systemName: "lock.fill")
							.font(.caption2)
							.foregroundColor(.green)
					}
				}
			}

			// Action buttons
			HStack(spacing: 8) {
				// Copy button — routes through copyVaultSecret so the poller
				// never captures the secret into clipboard history.
				Button(action: {
					clipboardManager.copyVaultSecret(item.content)
					vaultManager.noteActivity()
				}) {
					Image(systemName: "doc.on.doc")
						.font(.system(size: 14))
						.foregroundColor(.blue)
				}
				.buttonStyle(.borderless)
				.opacity(isHovered ? 1.0 : 0.3)
				.help("Copy to clipboard")

				// Delete button
				Button(action: {
					showingDeleteConfirmation = true
				}) {
					Image(systemName: "trash")
						.font(.system(size: 14))
						.foregroundColor(.red)
				}
				.buttonStyle(.borderless)
				.opacity(isHovered ? 1.0 : 0.3)
				.help("Delete from vault")
			}
		}
		.padding(.horizontal, 12)
		.padding(.vertical, 8)
		.background(
			RoundedRectangle(cornerRadius: 6)
				.fill(isHovered ? Color.accentColor.opacity(0.08) : Color.clear)
		)
		.onHover { hovering in
			isHovered = hovering
		}
		.confirmationDialog(
			"Delete from Vault?",
			isPresented: $showingDeleteConfirmation,
			titleVisibility: .visible
		) {
			Button("Delete", role: .destructive) {
				vaultManager.deleteVaultItem(item)
			}
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("This will permanently delete this item from your vault.")
		}
	}
}
