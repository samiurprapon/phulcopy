/*
 TOTPSegmentTests.swift
 PhulcopyTests

 Localhost/Others membership rules for the Authenticator tab segments.
*/

import XCTest

@testable import Phulcopy

final class TOTPSegmentTests: XCTestCase {
  private func account(isLocalhost: Bool) -> TOTPAccount {
    var account = TOTPAccount(issuer: "Svc", accountName: "dev", secret: "GEZDGNBVGY3TQOJQ")
    account.isLocalhost = isLocalhost
    return account
  }

  func testLocalhostSegmentContainsOnlyLocalhostAccounts() {
    let local = account(isLocalhost: true)
    let remote = account(isLocalhost: false)
    XCTAssertTrue(TOTPSegment.localhost.contains(local))
    XCTAssertFalse(TOTPSegment.localhost.contains(remote))
  }

  func testOthersSegmentContainsOnlyRemoteAccounts() {
    let local = account(isLocalhost: true)
    let remote = account(isLocalhost: false)
    XCTAssertFalse(TOTPSegment.others.contains(local))
    XCTAssertTrue(TOTPSegment.others.contains(remote))
  }

  func testTitles() {
    XCTAssertEqual(TOTPSegment.localhost.title, "Localhost")
    XCTAssertEqual(TOTPSegment.others.title, "Others")
  }

  func testAllCasesCoverEveryAccountExactlyOnce() {
    let accounts = [account(isLocalhost: true), account(isLocalhost: false)]
    for segment in TOTPSegment.allCases {
      XCTAssertEqual(accounts.filter { segment.contains($0) }.count, 1)
    }
  }
}
