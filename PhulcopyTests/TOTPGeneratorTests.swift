/*
 TOTPGeneratorTests.swift
 PhulcopyTests

 RFC 4226/6238 reference vectors for code generation and formatting.
*/

import XCTest

@testable import Phulcopy

final class TOTPGeneratorTests: XCTestCase {
  /// RFC 6238 Appendix B test secrets, Base32-encoded.
  private func base32(_ string: String) -> String {
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    let bits = string.utf8.flatMap { Array(String($0, radix: 2).padded(to: 8)).map { $0 == "1" } }
    var encoded = ""
    for index in stride(from: 0, to: bits.count, by: 5) {
      let chunk = bits[index..<min(index + 5, bits.count)]
      var value = 0
      for bit in chunk { value = (value << 1) | (bit ? 1 : 0) }
      value <<= 5 - chunk.count
      encoded.append(alphabet[value])
    }
    return encoded
  }

  private func account(
    secret: String,
    algorithm: TOTPAccount.Algorithm,
    digits: Int = 8
  ) -> TOTPAccount {
    var account = TOTPAccount(issuer: "", accountName: "", secret: base32(secret))
    account.algorithm = algorithm
    account.digits = digits
    return account
  }

  // RFC 6238 Appendix B, 8-digit vectors at the documented time steps.
  func testRFC6238Vectors() {
    let cases: [(TOTPAccount.Algorithm, String, UInt64, String)] = [
      (.sha1, "12345678901234567890", 59, "94287082"),
      (.sha1, "12345678901234567890", 1_111_111_109, "07081804"),
      (.sha1, "12345678901234567890", 1_234_567_890, "89005924"),
      (.sha1, "12345678901234567890", 2_000_000_000, "69279037"),
      (.sha1, "12345678901234567890", 20_000_000_000, "65353130"),
      (.sha256, "12345678901234567890123456789012", 59, "46119246"),
      (.sha256, "12345678901234567890123456789012", 1_111_111_109, "68084774"),
      (.sha512, "1234567890123456789012345678901234567890123456789012345678901234", 59, "90693936"),
      (.sha512, "1234567890123456789012345678901234567890123456789012345678901234", 1_234_567_890, "93441116"),
    ]
    for (algorithm, secret, timestamp, expected) in cases {
      let account = account(secret: secret, algorithm: algorithm)
      let code = TOTPGenerator.code(for: account, at: Date(timeIntervalSince1970: TimeInterval(timestamp)))
      XCTAssertEqual(code, expected, "algorithm \(algorithm) at T=\(timestamp)")
    }
  }

  func testCodeIsZeroPaddedToDigitCount() {
    let account = account(secret: "12345678901234567890", algorithm: .sha1, digits: 6)
    let code = TOTPGenerator.code(for: account, at: Date(timeIntervalSince1970: 59))
    XCTAssertEqual(code?.count, 6)
    XCTAssertEqual(code, "287082")  // last 6 digits of the 94287082 vector
  }

  func testUndecodableSecretReturnsNil() {
    let account = TOTPAccount(issuer: "", accountName: "", secret: "NOT!BASE32")
    XCTAssertNil(TOTPGenerator.code(for: account, at: Date(timeIntervalSince1970: 59)))
  }

  func testSecondsRemainingWithinPeriod() {
    let account = account(secret: "12345678901234567890", algorithm: .sha1)
    XCTAssertEqual(TOTPGenerator.secondsRemaining(for: account, at: Date(timeIntervalSince1970: 0)), 30)
    XCTAssertEqual(TOTPGenerator.secondsRemaining(for: account, at: Date(timeIntervalSince1970: 59)), 1)
    XCTAssertEqual(TOTPGenerator.secondsRemaining(for: account, at: Date(timeIntervalSince1970: 90)), 30)
  }

  func testFormattedGroupsDigits() {
    XCTAssertEqual(TOTPGenerator.formatted("123456"), "123 456")
    XCTAssertEqual(TOTPGenerator.formatted("12345678"), "1234 5678")
    XCTAssertEqual(TOTPGenerator.formatted("12345"), "123 45")
  }
}

extension String {
  fileprivate func padded(to length: Int) -> String {
    String(repeating: "0", count: length - count) + self
  }
}
