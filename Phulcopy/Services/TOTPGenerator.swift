/*
 TOTPGenerator.swift
 Phulcopy

 Stateless RFC 6238 time-based one-time password generation.
*/

import CryptoKit
import Foundation

nonisolated enum TOTPGenerator {
  /// Returns `nil` only if the stored secret can't be decoded.
  static func code(for account: TOTPAccount, at date: Date = Date()) -> String? {
    guard let key = Base32.decode(account.secret) else { return nil }
    let counter = UInt64(max(0, date.timeIntervalSince1970) / Double(account.period))
    return code(key: key, counter: counter, digits: account.digits, algorithm: account.algorithm)
  }

  /// From `period` down to 1, never 0.
  static func secondsRemaining(for account: TOTPAccount, at date: Date = Date()) -> Int {
    let elapsed = Int(date.timeIntervalSince1970) % account.period
    return account.period - elapsed
  }

  /// RFC 4226 HOTP: HMAC over the big-endian counter, dynamic truncation.
  static func code(key: Data, counter: UInt64, digits: Int, algorithm: TOTPAccount.Algorithm) -> String {
    let message = withUnsafeBytes(of: counter.bigEndian) { Data($0) }
    let symmetricKey = SymmetricKey(data: key)

    let mac: [UInt8]
    switch algorithm {
    case .sha1:
      // CryptoKit calls SHA-1 `Insecure`, but its known collision attacks don't break HMAC.
      // It is also the TOTP default, so most sites still use it.
      mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: symmetricKey))
    case .sha256:
      mac = Array(HMAC<SHA256>.authenticationCode(for: message, using: symmetricKey))
    case .sha512:
      mac = Array(HMAC<SHA512>.authenticationCode(for: message, using: symmetricKey))
    }

    // The hash picks its own code: its last 4 bits say which 4 bytes to use.
    // The top bit is dropped so signed and unsigned math give the same digits.
    let offset = Int(mac[mac.count - 1] & 0x0F)
    let truncated =
      (UInt32(mac[offset] & 0x7F) << 24)
      | (UInt32(mac[offset + 1]) << 16)
      | (UInt32(mac[offset + 2]) << 8)
      | UInt32(mac[offset + 3])

    var modulus: UInt32 = 1
    for _ in 0..<digits { modulus *= 10 }
    let value = truncated % modulus
    let raw = String(value)
    return String(repeating: "0", count: max(0, digits - raw.count)) + raw
  }

  /// For example "123 456" or "1234 5678".
  static func formatted(_ code: String) -> String {
    let groupSize = code.count == 8 ? 4 : 3
    var result = ""
    for (index, char) in code.enumerated() {
      if index > 0 && index % groupSize == 0 { result.append(" ") }
      result.append(char)
    }
    return result
  }
}
