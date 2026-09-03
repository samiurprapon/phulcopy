//
//  VaultTabView.swift
//  Phulcopy
//
//  Main vault interface (locked/unlocked states)
//

import SwiftUI

struct VaultTabView: View {
	@Environment(VaultManager.self) private var vaultManager
	@State private var showingAddItemSheet = false
	@State private var isAttemptingUnlock = false
	@State private var unlockErrorMessage: String?

	var body: some View {
		Group {
			if vaultManager.isVaultUnlocked {
				unlockedVaultView
			} else {
				lockedVaultView
			}
		}
		.sheet(isPresented: $showingAddItemSheet) {
			AddVaultItemSheet()
		}
	}

	private var lockedVaultView: some View {
		VStack(spacing: 20) {
			Image(systemName: "lock.shield.fill")
				.font(.system(size: 60))
				.foregroundColor(.accentColor)

			Text("Vault is Locked")
				.font(.title2)
				.fontWeight(.semibold)

			Text("Click the button below to unlock your secure vault")
				.font(.body)
				.foregroundColor(.secondary)
				.multilineTextAlignment(.center)

			if isAttemptingUnlock {
				ProgressView()
					.scaleEffect(0.8)
			} else {
				Button(action: {
					attemptUnlock()
				}) {
					HStack {
						Image(systemName: BiometricAuthService.shared.getBiometricIconName())
							.font(.title3)
						Text("Unlock Vault")
							.fontWeight(.medium)
					}
					.frame(maxWidth: .infinity)
				}
				.buttonStyle(.borderedProminent)
				.controlSize(.large)
			}

			if let unlockErrorMessage {
				Text(unlockErrorMessage)
					.font(.caption)
					.foregroundColor(.red)
					.multilineTextAlignment(.center)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.padding(40)
	}

	private var unlockedVaultView: some View {
		VStack(spacing: 0) {
			// Vault header with item count
			HStack {
				Text("Vault")
					.font(.headline)
					.foregroundColor(.primary)

				Spacer()

				Text("\(vaultManager.vaultItems.count) items")
					.font(.caption)
					.foregroundColor(.secondary)

				Button(action: {
					showingAddItemSheet = true
				}) {
					Image(systemName: "plus")
						.font(.callout)
						.fontWeight(.semibold)
				}
				.buttonStyle(.borderless)
				.help("Add item to vault")
			}
			.padding(.horizontal, 16)
			.padding(.vertical, 8)

			Divider()

			// Vault items list
			if vaultManager.vaultItems.isEmpty {
				emptyVaultView
			} else {
				vaultItemsList
			}
		}
	}

	private var emptyVaultView: some View {
		VStack(spacing: 12) {
			Image(systemName: "lock.shield")
				.font(.largeTitle)
				.foregroundColor(.secondary)
			Text("Vault is empty")
				.font(.headline)
				.foregroundColor(.secondary)
			Text("Add sensitive items to keep them secure")
				.font(.subheadline)
				.foregroundColor(.primary)
				.multilineTextAlignment(.center)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.padding(40)
	}

	private var vaultItemsList: some View {
		ScrollView {
			LazyVStack(spacing: 4) {
				ForEach(vaultManager.vaultItems) { item in
					VaultItemRow(item: item)
				}
			}
			.padding(.horizontal, 8)
			.padding(.vertical, 4)
		}
	}

	// MARK: - Helper Methods

	private func attemptUnlock() {
		guard !isAttemptingUnlock else { return }

		isAttemptingUnlock = true
		unlockErrorMessage = nil

		Task {
			do {
				try await vaultManager.unlockVault()
			} catch {
				// User cancel is a normal exit, not an error worth showing.
				if !error.localizedDescription.contains("cancel") {
					unlockErrorMessage = error.localizedDescription
				}
			}
			isAttemptingUnlock = false
		}
	}
}
