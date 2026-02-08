//
//  VaultManager.swift
//  Phulcopy
//
//  Main vault business logic and state management
//

import SwiftUI
import Combine

class VaultManager: ObservableObject {
	// MARK: - Published Properties
	@Published var vaultItems: [VaultItem] = []
	@Published var isVaultUnlocked: Bool = false
	@Published var lastUnlockTime: Date?
	@Published var selectedVaultItem: VaultItem?

	// MARK: - Dependencies
	private let databaseService: DatabaseService
	private let biometricService: BiometricAuthService

	// MARK: - Settings
	@AppStorage(AppConstants.UserDefaultsKeys.vaultRequireBiometric)
	var requireBiometric: Bool = false  // Disabled by default

	@AppStorage(AppConstants.UserDefaultsKeys.vaultAutoLockTimer)
	private var autoLockTimer: VaultAutoLockTimer = .fiveMinutes

	private var autoLockWorkItem: DispatchWorkItem?

	// MARK: - Initialization
	init(
		databaseService: DatabaseService = .shared,
		biometricService: BiometricAuthService = .shared
	) {
		self.databaseService = databaseService
		self.biometricService = biometricService

		// Check if vault should be locked on init
		checkVaultLockStatus()
	}

	// MARK: - Lock/Unlock Management
	func unlockVault() async throws {
		// Read requireBiometric before async call
		let needsBiometric = requireBiometric

		if needsBiometric {
			try await biometricService.authenticate()
		}

		// Update all state on main actor in one block
		await MainActor.run {
			self.isVaultUnlocked = true
			self.lastUnlockTime = Date()
			self.resetAutoLockTimer()
		}

		// Load vault items from database
		await loadVaultItems()
	}

	func lockVault() {
		isVaultUnlocked = false
		lastUnlockTime = nil
		vaultItems = []
		cancelAutoLockTimer()
	}

	func checkVaultLockStatus() {
		guard isVaultUnlocked,
			  let lastUnlock = lastUnlockTime,
			  autoLockTimer != .never else {
			return
		}

		let timeSinceUnlock = Date().timeIntervalSince(lastUnlock)
		if timeSinceUnlock > autoLockTimer.timeInterval {
			lockVault()
		}
	}

	// MARK: - Vault Item Operations
	func addToVault(
		content: String,
		itemType: VaultItemType = .general,
		metadata: VaultMetadata? = nil
	) async throws {
		guard isVaultUnlocked else {
			throw VaultError.vaultLocked
		}

		let vaultItem = VaultItem(
			content: content,
			itemType: itemType,
			metadata: metadata,
			isEncrypted: false  // Reserved for future encryption support
		)

		try await databaseService.insertVaultItem(vaultItem)
		await loadVaultItems()
		await MainActor.run {
			resetAutoLockTimer()
		}
	}

	func copyFromVault(_ item: VaultItem) async throws {
		// Check if vault should be locked
		checkVaultLockStatus()

		guard isVaultUnlocked else {
			throw VaultError.vaultLocked
		}

		// Copy to clipboard
		let pasteboard = NSPasteboard.general
		pasteboard.clearContents()
		pasteboard.setString(item.content, forType: .string)

		await MainActor.run {
			resetAutoLockTimer()
		}
	}

	func updateVaultItem(_ item: VaultItem) async throws {
		guard isVaultUnlocked else {
			throw VaultError.vaultLocked
		}

		var updatedItem = item
		updatedItem.updatedAt = Date()

		try await databaseService.updateVaultItem(updatedItem)
		await loadVaultItems()
		await MainActor.run {
			resetAutoLockTimer()
		}
	}

	func deleteVaultItem(_ item: VaultItem) async throws {
		guard isVaultUnlocked else {
			throw VaultError.vaultLocked
		}

		try await databaseService.deleteVaultItem(item.id)
		await loadVaultItems()
		await MainActor.run {
			resetAutoLockTimer()
		}
	}

	func deleteAllVaultItems() async throws {
		guard isVaultUnlocked else {
			throw VaultError.vaultLocked
		}

		try await databaseService.deleteAllVaultItems()
		await loadVaultItems()
		await MainActor.run {
			resetAutoLockTimer()
		}
	}

	// MARK: - Private Methods
	private func loadVaultItems() async {
		print("Loading vault items from database...")
		let items = await databaseService.fetchAllVaultItems()
		print("Loaded \(items.count) vault items")
		await MainActor.run {
			self.vaultItems = items
			print("Vault items updated: \(self.vaultItems.count) items")
		}
	}

	private func resetAutoLockTimer() {
		guard autoLockTimer != .never else { return }

		cancelAutoLockTimer()

		let workItem = DispatchWorkItem { [weak self] in
			self?.lockVault()
		}

		autoLockWorkItem = workItem
		DispatchQueue.main.asyncAfter(
			deadline: .now() + autoLockTimer.timeInterval,
			execute: workItem
		)
	}

	private func cancelAutoLockTimer() {
		autoLockWorkItem?.cancel()
		autoLockWorkItem = nil
	}
}

// MARK: - Vault Errors

enum VaultError: LocalizedError {
	case vaultLocked
	case authenticationFailed
	case databaseError(String)

	var errorDescription: String? {
		switch self {
		case .vaultLocked:
			return "Vault is locked. Please authenticate to continue."
		case .authenticationFailed:
			return "Authentication failed. Please try again."
		case .databaseError(let message):
			return "Database error: \(message)"
		}
	}
}
