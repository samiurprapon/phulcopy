/*
 PasswordGeneratorTests.swift
 PhulcopyTests

 Character-pool resolution, RNG generation invariants, entropy and strength
 classification.
*/

import XCTest

@testable import Phulcopy

final class PasswordGeneratorTests: XCTestCase {
  private func options(
    length: Int = 16,
    lowercase: Bool = false,
    uppercase: Bool = false,
    digits: Bool = false,
    symbols: Bool = false,
    excludeAmbiguous: Bool = false
  ) -> PasswordOptions {
    PasswordOptions(
      length: length,
      useLowercase: lowercase,
      useUppercase: uppercase,
      useDigits: digits,
      useSymbols: symbols,
      excludeAmbiguous: excludeAmbiguous
    )
  }

  // MARK: - Character Pool

  func testRegenCountdownRunsFromFullToEmptyInFewSteps() {
    let start = Date(timeIntervalSinceReferenceDate: 1_000)
    let countdown = RegenCountdown(start: start, interval: 30)
    XCTAssertEqual(countdown.remaining(at: start), 1)
    XCTAssertEqual(countdown.remaining(at: start + 15), 0.5, accuracy: 0.001)
    XCTAssertEqual(countdown.remaining(at: start + 30), 0)
    XCTAssertEqual(countdown.remaining(at: start - 5), 1)
    XCTAssertEqual(countdown.remaining(at: start + 99), 0)
    XCTAssertEqual(countdown.stepDuration, 0.5)
  }

  func testPoolIncludesOnlySelectedSets() {
    XCTAssertEqual(options().characterPool, [])
    XCTAssertEqual(options(lowercase: true).characterPool, PasswordOptions.lowercase)
    XCTAssertEqual(
      options(lowercase: true, digits: true).characterPool, PasswordOptions.lowercase + PasswordOptions.digits)
    XCTAssertEqual(
      options(lowercase: true, uppercase: true, digits: true, symbols: true).characterPool.count,
      26 + 26 + 10 + PasswordOptions.symbols.count
    )
  }

  func testPoolExcludesAmbiguousCharacters() {
    let pool = options(lowercase: true, uppercase: true, digits: true, excludeAmbiguous: true).characterPool
    XCTAssertTrue(pool.allSatisfy { !PasswordOptions.ambiguous.contains($0) })
    XCTAssertEqual(pool.count, 26 + 26 + 10 - 5)  // l, I, O, 0, 1 removed
  }

  // MARK: - Generation

  func testGeneratedPasswordUsesOnlyPoolCharacters() {
    let pool = Set(options(lowercase: true, digits: true).characterPool)
    let password = PasswordGeneratorService.generate(options: options(length: 128, lowercase: true, digits: true))
    XCTAssertEqual(password.count, 128)
    XCTAssertTrue(password.allSatisfy { pool.contains($0) })
  }

  func testGeneratedPasswordRespectsAmbiguousExclusion() {
    let password = PasswordGeneratorService.generate(
      options: options(length: 256, lowercase: true, uppercase: true, digits: true, excludeAmbiguous: true)
    )
    XCTAssertTrue(password.allSatisfy { !PasswordOptions.ambiguous.contains($0) })
  }

  func testEmptyPoolProducesEmptyPassword() {
    XCTAssertEqual(PasswordGeneratorService.generate(options: options()), "")
  }

  func testZeroLengthProducesEmptyPassword() {
    XCTAssertEqual(PasswordGeneratorService.generate(options: options(length: 0, lowercase: true)), "")
  }

  func testNegativeLengthProducesEmptyPassword() {
    XCTAssertEqual(PasswordGeneratorService.generate(options: options(length: -5, lowercase: true)), "")
  }

  func testRNGFailureReturnsEmptyStringInsteadOfTruncatedPassword() {
    var remaining = 3
    let password = PasswordGeneratorService.generate(
      options: options(length: 16, lowercase: true),
      nextRandomByte: {
        guard remaining > 0 else { return nil }
        remaining -= 1
        return 0
      }
    )
    XCTAssertEqual(password, "")
  }

  // MARK: - Entropy and Strength

  func testEntropyBits() {
    XCTAssertEqual(PasswordGeneratorService.entropyBits(for: options()), 0)
    XCTAssertEqual(PasswordGeneratorService.entropyBits(for: options(length: 0, lowercase: true)), 0)
    // 16 chars from 26 lowercase: 16 * log2(26) ≈ 75.2
    XCTAssertEqual(
      PasswordGeneratorService.entropyBits(for: options(length: 16, lowercase: true)),
      16 * log2(26), accuracy: 0.0001
    )
  }

  func testStrengthBands() {
    // 6 digits: 6 * log2(10) ≈ 19.9 bits -> weak
    XCTAssertEqual(PasswordGeneratorService.strength(for: options(length: 6, digits: true)), .weak)
    // 12 digits: ≈ 39.9 bits -> weak (still below 40)
    XCTAssertEqual(PasswordGeneratorService.strength(for: options(length: 12, digits: true)), .weak)
    // 13 digits: ≈ 43.2 bits -> fair
    XCTAssertEqual(PasswordGeneratorService.strength(for: options(length: 13, digits: true)), .fair)
    // 16 lowercase: ≈ 75.2 bits -> strong
    XCTAssertEqual(PasswordGeneratorService.strength(for: options(length: 16, lowercase: true)), .strong)
  }
}
