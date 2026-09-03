//
//  AddVaultItemSheet.swift
//  Phulcopy
//
//  Add item to vault sheet
//

import SwiftUI

struct AddVaultItemSheet: View {
	@Environment(\.dismiss) var dismiss
	@Environment(VaultManager.self) private var vaultManager

	@State private var content = ""
	@State private var itemType: VaultItemType = .general
	@State private var notes = ""
	@State private var errorMessage: String?

	var body: some View {
		VStack(spacing: 20) {
			Text("Add to Vault")
				.font(.headline)

			VStack(alignment: .leading, spacing: 8) {
				Text("Type")
					.font(.caption)
					.foregroundColor(.secondary)

				Picker("", selection: $itemType) {
					ForEach(VaultItemType.allCases, id: \.self) { type in
						HStack {
							Image(systemName: type.icon)
							Text(type.description)
						}.tag(type)
					}
				}
				.pickerStyle(.menu)
			}

			VStack(alignment: .leading, spacing: 8) {
				Text("Content")
					.font(.caption)
					.foregroundColor(.secondary)

				TextEditor(text: $content)
					.frame(height: 100)
					.border(Color.secondary.opacity(0.3))
			}

			VStack(alignment: .leading, spacing: 8) {
				Text("Notes (optional)")
					.font(.caption)
					.foregroundColor(.secondary)

				TextEditor(text: $notes)
					.frame(height: 60)
					.border(Color.secondary.opacity(0.3))
			}

			if let errorMessage {
				Text(errorMessage)
					.font(.caption)
					.foregroundColor(.red)
			}

			HStack(spacing: 12) {
				Button("Cancel") {
					dismiss()
				}
				.buttonStyle(.bordered)

				Button("Add") {
					do {
						try vaultManager.addToVault(
							content: content,
							itemType: itemType,
							metadata: VaultMetadata(notes: notes.isEmpty ? nil : notes)
						)
						dismiss()
					} catch {
						errorMessage = error.localizedDescription
					}
				}
				.buttonStyle(.borderedProminent)
				.disabled(content.isEmpty)
			}
		}
		.padding()
		.frame(width: 400, height: 420)
	}
}
