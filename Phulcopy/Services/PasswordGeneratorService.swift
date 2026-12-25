//
//  PasswordGeneratorService.swift
//  Phulcopy
//
//  Stateless password generator backed by a cryptographically secure RNG.
//

import Foundation
import Security

nonisolated enum PasswordGeneratorService {
  /// Uses rejection sampling, because a plain modulo would favor some characters, and
  /// good parents don't have favorites.
  /// Returns an empty string if the pool is empty, length is non-positive, or the RNG fails.
  static func generate(
    options: PasswordOptions,
    nextRandomByte: () -> UInt8? = defaultRandomByte
  ) -> String {
    let pool = options.characterPool
    guard !pool.isEmpty, options.length > 0 else { return "" }
    let poolSize = pool.count

    // Bytes from `limit` up would favor the start of the pool.
    let limit = 256 - (256 % poolSize)

    var result = ""
    result.reserveCapacity(options.length)

    for _ in 0..<options.length {
      var byte: UInt8 = 0
      var attempts = 0
      repeat {
        guard let sampled = nextRandomByte() else { return "" }
        byte = sampled
        attempts += 1
      } while byte >= limit && attempts < 256
      result.append(pool[Int(byte) % poolSize])
    }
    return result
  }

  private static func defaultRandomByte() -> UInt8? {
    var byte: UInt8 = 0
    guard SecRandomCopyBytes(kSecRandomDefault, 1, &byte) == errSecSuccess else {
      return nil
    }
    return byte
  }

  static func entropyBits(for options: PasswordOptions) -> Double {
    let poolSize = Double(options.characterPool.count)
    guard poolSize > 1, options.length > 0 else { return 0 }
    return Double(options.length) * log2(poolSize)
  }

  static func strength(for options: PasswordOptions) -> PasswordStrength {
    let bits = entropyBits(for: options)
    if bits < AppConstants.Password.weakThreshold { return .weak }
    if bits < AppConstants.Password.strongThreshold { return .fair }
    return .strong
  }
}
