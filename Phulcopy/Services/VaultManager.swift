//
//  VaultManager.swift
//  Phulcopy
//
//  Vault business logic: lock/unlock gating, auto-lock timer, item CRUD.
//

import Observation
import SwiftUI

@Observable
final class VaultManager {
	// MARK: - Observable State

	var vaultItems: [VaultItem] = []
	var isVaultUnlocked = false

	// MARK: - Dependencies

	private let databaseService: DatabaseService
	private let biometricService: BiometricAuthService

	// MARK: - Settings

	// Ignored for observation like ClipboardManager's settings — views that
	// need to re-render on change read their own @AppStorage.
	@ObservationIgnored
	@AppStorage(AppConstants.UserDefaultsKeys.vaultRequireBiometric)
	private var requireBiometric = AppConstants.Vault.defaultRequireBiometric

	@ObservationIgnored
	@AppStorage(AppConstants.UserDefaultsKeys.vaultAutoLockTimer)
	private var autoLockTimer: VaultAutoLockTimer = AppConstants.Vault.defaultAutoLockTimer

	@ObservationIgnored private var autoLockWorkItem: DispatchWorkItem?

	// MARK: - Initialization

	init(
		databaseService: DatabaseService = .shared,
		biometricService: BiometricAuthService = .shared
	) {
		self.databaseService = databaseService
		self.biometricService = biometricService
	}

	// MARK: - Lock/Unlock

	/// Biometric (or device-password) gate in front of the vault contents.
	/// The system authentication dialog is presented by LocalAuthentication.
	func unlockVault() async throws {
		if requireBiometric {
			try await biometricService.authenticate()
		}

		isVaultUnlocked = true
		vaultItems = databaseService.fetchAllVaultItems()
		resetAutoLockTimer()
	}

	func lockVault() {
		isVaultUnlocked = false
		vaultItems = []
		cancelAutoLockTimer()
	}

	/// Call after any user interaction with unlocked vault data (e.g. copying)
	/// to push the auto-lock deadline back.
	func noteActivity() {
		guard isVaultUnlocked else { return }
		resetAutoLockTimer()
	}

	// MARK: - Vault Item Operations

	func addToVault(
		content: String,
		itemType: VaultItemType = .general,
		metadata: VaultMetadata? = nil
	) throws {
		guard isVaultUnlocked else {
			throw VaultError.vaultLocked
		}

		try databaseService.insertVaultItem(
			VaultItem(content: content, itemType: itemType, metadata: metadata)
		)
		vaultItems = databaseService.fetchAllVaultItems()
		resetAutoLockTimer()
	}

	/// Moves a clipboard clipping into the vault, unlocking first if needed.
	/// Returns false when authentication is cancelled or fails — the caller
	/// must then leave the clipping in place.
	func moveToVault(_ item: ClipboardItem) async -> Bool {
		if !isVaultUnlocked {
			try? await unlockVault()
		}
		guard isVaultUnlocked else { return false }

		do {
			try addToVault(content: item.content)
			return true
		} catch {
			return false
		}
	}

	func deleteVaultItem(_ item: VaultItem) {
		databaseService.deleteVaultItem(item.id)
		vaultItems.removeAll { $0.id == item.id }
	}

	// MARK: - Auto-Lock

	private func resetAutoLockTimer() {
		cancelAutoLockTimer()
		guard autoLockTimer != .never else { return }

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

	var errorDescription: String? {
		switch self {
		case .vaultLocked:
			return "Vault is locked. Unlock it to continue."
		}
	}
}
