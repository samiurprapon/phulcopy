/*
 Base32.swift
 Phulcopy

 RFC 4648 Base32 decoding for TOTP setup keys.
*/

import Foundation

nonisolated enum Base32 {
  // 0 and 1 are missing on purpose: people typing a key by hand mix them up with O and I.
  private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)

  /// 0xFF marks bytes outside the alphabet.
  private static let lookup: [UInt8] = {
    var table = [UInt8](repeating: 0xFF, count: 256)
    for (index, byte) in alphabet.enumerated() {
      table[Int(byte)] = UInt8(index)
    }
    return table
  }()

  /// Uppercases and removes spaces, dashes and `=` padding.
  static func normalize(_ input: String) -> String {
    input.uppercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "=" }
  }

  /// Expects the output of `normalize`. Returns `nil` for an invalid character or
  /// when there isn't a full byte of data.
  static func decode(_ input: String) -> Data? {
    let bytes = Array(input.utf8)
    guard !bytes.isEmpty else { return nil }

    var output = Data()
    output.reserveCapacity(bytes.count * 5 / 8)
    var buffer: UInt32 = 0
    var bitsLeft = 0

    for byte in bytes {
      let value = lookup[Int(byte)]
      guard value != 0xFF else { return nil }
      buffer = (buffer << 5) | UInt32(value)
      bitsLeft += 5
      if bitsLeft >= 8 {
        bitsLeft -= 8
        output.append(UInt8(truncatingIfNeeded: buffer >> UInt32(bitsLeft)))
      }
    }
    return output.isEmpty ? nil : output
  }
}
