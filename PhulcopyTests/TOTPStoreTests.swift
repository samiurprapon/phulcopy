/*
 TOTPStoreTests.swift
 PhulcopyTests

 Keychain load failures must retry cleanly and never overwrite stored 2FA accounts.
*/

import XCTest
import os

@testable import Phulcopy

@MainActor
final class TOTPStoreTests: XCTestCase {
  private func account(_ issuer: String, secret: String = "GEZDGNBVGY3TQOJQ") -> TOTPAccount {
    TOTPAccount(issuer: issuer, accountName: "user@example.com", secret: secret)
  }

  func testFailedLoadBlocksAddAndNeverWritesToKeychain() {
    var writeCalls = 0
    let store = TOTPStore(
      read: { throw TOTPStoreError.keychain(errSecAuthFailed) },
      write: { _ in writeCalls += 1 }
    )

    store.loadIfNeeded()
    XCTAssertTrue(store.isLoadFailed)
    XCTAssertNotNil(store.lastError)
    XCTAssertEqual(store.accounts, [])

    XCTAssertThrowsError(try store.add(account("GitHub"))) { error in
      guard case TOTPStoreError.loadFailed = error else {
        return XCTFail("expected loadFailed, got \(error)")
      }
    }
    XCTAssertEqual(writeCalls, 0)
    XCTAssertEqual(store.accounts, [])
  }

  func testFailedLoadCanRetryAndRecoverBeforeAdding() throws {
    let existing = account("Existing", secret: "JBSWY3DPEHPK3PXP")
    var attempts = 0
    var persisted: [TOTPAccount] = [existing]

    let store = TOTPStore(
      read: {
        attempts += 1
        if attempts == 1 { throw TOTPStoreError.keychain(errSecUserCanceled) }
        return persisted
      },
      write: { persisted = $0 }
    )

    store.loadIfNeeded()
    XCTAssertTrue(store.isLoadFailed)
    XCTAssertEqual(store.accounts, [])

    store.loadIfNeeded()
    XCTAssertFalse(store.isLoadFailed)
    XCTAssertNil(store.lastError)
    XCTAssertEqual(store.accounts, [existing])

    let added = account("New")
    try store.add(added)
    XCTAssertEqual(persisted, [existing, added])
    XCTAssertEqual(store.accounts, [existing, added])
  }

  func testUpdateReportsFailedWriteAndKeepsTheOldAccount() {
    let original = account("GitHub")
    let writeFails = OSAllocatedUnfairLock(initialState: true)
    let store = TOTPStore(
      read: { [original] },
      write: { _ in if writeFails.withLock({ $0 }) { throw TOTPStoreError.keychain(errSecInteractionNotAllowed) } }
    )
    store.loadIfNeeded()
    var edited = original
    edited.issuer = "Edited"

    XCTAssertFalse(store.update(edited))
    XCTAssertEqual(store.accounts, [original])
    XCTAssertNotNil(store.lastError)

    writeFails.withLock { $0 = false }
    XCTAssertTrue(store.update(edited))
    XCTAssertEqual(store.accounts, [edited])
    XCTAssertNil(store.lastError)
  }

  func testMutationsAreBlockedWhileLoadFailed() {
    var writeCalls = 0
    let store = TOTPStore(
      read: { throw TOTPStoreError.keychain(errSecAuthFailed) },
      write: { _ in writeCalls += 1 }
    )

    store.loadIfNeeded()
    let sample = account("GitHub")
    store.remove(sample)
    store.update(sample)
    XCTAssertEqual(writeCalls, 0)
  }
}
