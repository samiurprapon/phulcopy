/*
 TOTPStore.swift
 Phulcopy

 Owns the 2FA account list and persists it to the Keychain.
*/

import Foundation
import Observation
import Security

enum TOTPStoreError: LocalizedError {
	case duplicate
	case keychain(OSStatus)

	var errorDescription: String? {
		switch self {
		case .duplicate:
			return "This account is already added."
		case .keychain(let status):
			let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
			return "Keychain error: \(message)"
		}
	}
}

/* Secrets never touch UserDefaults: the whole account list is encoded as one
   JSON blob in a single generic-password Keychain item. One item keeps reads
   to a single Keychain call (and at most one access prompt for unsigned debug
   builds). Loading is lazy so launching the app never hits the Keychain.
   Main-thread only, like ClipboardManager. */
@Observable
final class TOTPStore {
	/// Oldest-first, in the order the user added them.
	private(set) var accounts: [TOTPAccount] = []
	/// Last load/save failure, surfaced in the 2FA tab.
	private(set) var lastError: String?

	@ObservationIgnored private var didLoad = false

	private static let service = AppConstants.TOTP.keychainService
	private static let keychainAccount = AppConstants.TOTP.keychainAccount

	// MARK: - Mutations

	func loadIfNeeded() {
		guard !didLoad else { return }
		didLoad = true
		do {
			accounts = try Self.readFromKeychain()
			lastError = nil
		} catch {
			lastError = error.localizedDescription
		}
	}

	/// Appends `account`; throws on duplicate or if the Keychain write fails
	/// (in which case the in-memory list is left unchanged).
	func add(_ account: TOTPAccount) throws {
		loadIfNeeded()
		guard !accounts.contains(where: { $0.isDuplicate(of: account) }) else {
			throw TOTPStoreError.duplicate
		}
		let updated = accounts + [account]
		try Self.writeToKeychain(updated)
		accounts = updated
		lastError = nil
	}

	func remove(_ account: TOTPAccount) {
		commit(accounts.filter { $0.id != account.id })
	}

	/// Replaces the stored account with the same id (labels, segment, backup codes).
	func update(_ account: TOTPAccount) {
		guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
		var updated = accounts
		updated[index] = account
		commit(updated)
	}

	func setBackupCode(_ codeId: BackupCode.ID, used: Bool, in account: TOTPAccount) {
		guard var current = accounts.first(where: { $0.id == account.id }),
		      let index = current.backupCodes.firstIndex(where: { $0.id == codeId }) else { return }
		current.backupCodes[index].isUsed = used
		update(current)
	}

	/// Writes `updated` and publishes it only if the Keychain accepted it.
	private func commit(_ updated: [TOTPAccount]) {
		do {
			try Self.writeToKeychain(updated)
			accounts = updated
			lastError = nil
		} catch {
			lastError = error.localizedDescription
		}
	}

	// MARK: - Keychain

	private static var baseQuery: [String: Any] {
		[
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: service,
			kSecAttrAccount as String: keychainAccount,
		]
	}

	private static func readFromKeychain() throws -> [TOTPAccount] {
		var query = baseQuery
		query[kSecReturnData as String] = true
		query[kSecMatchLimit as String] = kSecMatchLimitOne

		var result: CFTypeRef?
		let status = SecItemCopyMatching(query as CFDictionary, &result)
		if status == errSecItemNotFound { return [] }
		guard status == errSecSuccess, let data = result as? Data else {
			throw TOTPStoreError.keychain(status)
		}
		return try JSONDecoder().decode([TOTPAccount].self, from: data)
	}

	private static func writeToKeychain(_ accounts: [TOTPAccount]) throws {
		let data = try JSONEncoder().encode(accounts)
		let attributes: [String: Any] = [kSecValueData as String: data]

		let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
		if status == errSecItemNotFound {
			var addQuery = baseQuery
			addQuery[kSecValueData as String] = data
			addQuery[kSecAttrLabel as String] = "Phulcopy 2FA Accounts"
			// Readable only while the Mac is unlocked; never migrates to another device.
			addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
			let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
			guard addStatus == errSecSuccess else { throw TOTPStoreError.keychain(addStatus) }
		} else if status != errSecSuccess {
			throw TOTPStoreError.keychain(status)
		}
	}
}
