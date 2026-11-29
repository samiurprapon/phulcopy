//
//  PasswordGeneratorService.swift
//  Phulcopy
//
//  Stateless password generator backed by a cryptographically secure RNG.
//

import Foundation
import Security

nonisolated enum PasswordGeneratorService {
	/// Generates a password using `SecRandomCopyBytes` with rejection sampling
	/// to eliminate modulo bias. Returns an empty string if the pool is empty.
	static func generate(options: PasswordOptions) -> String {
		let pool = options.characterPool
		guard !pool.isEmpty else { return "" }
		let poolSize = pool.count

		// First biased byte value: bytes >= limit would over-index small pool slots.
		let limit = 256 - (256 % poolSize)

		var result = ""
		result.reserveCapacity(options.length)

		for _ in 0..<options.length {
			var byte: UInt8 = 0
			var attempts = 0
			repeat {
				// On the vanishingly unlikely RNG failure, return what we have so far.
				guard SecRandomCopyBytes(kSecRandomDefault, 1, &byte) == errSecSuccess else {
					return result
				}
				attempts += 1
			} while byte >= limit && attempts < 256 // rejection sampling
			result.append(pool[Int(byte) % poolSize])
		}
		return result
	}

	/// Entropy of the generated password, in bits: length * log2(poolSize).
	static func entropyBits(for options: PasswordOptions) -> Double {
		let poolSize = Double(options.characterPool.count)
		guard poolSize > 1, options.length > 0 else { return 0 }
		return Double(options.length) * log2(poolSize)
	}

	/// Maps entropy to a coarse strength band.
	static func strength(for options: PasswordOptions) -> PasswordStrength {
		let bits = entropyBits(for: options)
		if bits < AppConstants.Password.weakThreshold { return .weak }
		if bits < AppConstants.Password.strongThreshold { return .fair }
		return .strong
	}
}
