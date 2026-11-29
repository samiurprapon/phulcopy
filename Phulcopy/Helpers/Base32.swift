/*
 Base32.swift
 Phulcopy

 RFC 4648 Base32 decoding for TOTP setup keys.
*/

import Foundation

nonisolated enum Base32 {
	private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)

	/// 0xFF marks bytes outside the alphabet.
	private static let lookup: [UInt8] = {
		var table = [UInt8](repeating: 0xFF, count: 256)
		for (index, byte) in alphabet.enumerated() {
			table[Int(byte)] = UInt8(index)
		}
		return table
	}()

	/// Uppercases and strips the separators people paste setup keys with
	/// (spaces, dashes) plus `=` padding, which decoding does not need.
	static func normalize(_ input: String) -> String {
		input.uppercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "=" }
	}

	/// Decodes a normalized Base32 string. Returns nil for empty input or any
	/// character outside the alphabet.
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
		// A key shorter than one byte cannot seed an HMAC meaningfully.
		return output.isEmpty ? nil : output
	}
}
