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
  case loadFailed
  case keychain(OSStatus)

  var errorDescription: String? {
    switch self {
    case .duplicate:
      return "This account is already added."
    case .loadFailed:
      return "Saved accounts could not be loaded from Keychain. Retry before adding or editing."
    case .keychain(let status):
      let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
      return "Keychain error: \(message)"
    }
  }
}

/// Keeps all accounts in one Keychain item, so macOS asks for access at most once.
/// Loads on first use, so launching the app never triggers that prompt.
@Observable
final class TOTPStore {
  private enum LoadState {
    case notLoaded
    case loaded
    case failed
  }

  /// Oldest first.
  private(set) var accounts: [TOTPAccount] = []
  private(set) var lastError: String?
  private var loadState: LoadState = .notLoaded

  /// True when the last Keychain read failed; mutations are blocked until a retry succeeds.
  var isLoadFailed: Bool { loadState == .failed }

  @ObservationIgnored private let read: @MainActor () throws -> [TOTPAccount]
  @ObservationIgnored private let write: @MainActor ([TOTPAccount]) throws -> Void

  private static let service = AppConstants.TOTP.keychainService
  private static let keychainAccount = AppConstants.TOTP.keychainAccount

  init(
    read: @escaping @MainActor () throws -> [TOTPAccount] = TOTPStore.readFromKeychain,
    write: @escaping @MainActor ([TOTPAccount]) throws -> Void = TOTPStore.writeToKeychain
  ) {
    self.read = read
    self.write = write
  }

  // MARK: - Mutations

  func loadIfNeeded() {
    guard loadState != .loaded else { return }
    do {
      accounts = try read()
      lastError = nil
      loadState = .loaded
    } catch {
      loadState = .failed
      lastError = error.localizedDescription
    }
  }

  /// Throws on a failed load, duplicate or failed Keychain write, leaving the list unchanged.
  func add(_ account: TOTPAccount) throws {
    loadIfNeeded()
    guard loadState == .loaded else {
      throw TOTPStoreError.loadFailed
    }
    guard !accounts.contains(where: { $0.isDuplicate(of: account) }) else {
      throw TOTPStoreError.duplicate
    }
    let updated = accounts + [account]
    try write(updated)
    accounts = updated
    lastError = nil
  }

  func remove(_ account: TOTPAccount) {
    commit(accounts.filter { $0.id != account.id })
  }

  /// Returns whether the change was saved. On failure the list is unchanged.
  @discardableResult
  func update(_ account: TOTPAccount) -> Bool {
    guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return false }
    var updated = accounts
    updated[index] = account
    return commit(updated)
  }

  func setBackupCode(_ codeId: BackupCode.ID, used: Bool, in account: TOTPAccount) {
    guard var current = accounts.first(where: { $0.id == account.id }),
      let index = current.backupCodes.firstIndex(where: { $0.id == codeId })
    else { return }
    current.backupCodes[index].isUsed = used
    update(current)
  }

  /// Writes `updated` and publishes it only if the Keychain accepted it.
  @discardableResult
  private func commit(_ updated: [TOTPAccount]) -> Bool {
    guard loadState == .loaded else { return false }
    do {
      try write(updated)
      accounts = updated
      lastError = nil
      return true
    } catch {
      lastError = error.localizedDescription
      return false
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
