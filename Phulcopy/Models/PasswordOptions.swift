//
//  PasswordOptions.swift
//  Phulcopy
//
//  Value type describing how a password should be generated, plus the
//  strength classification used by the generator UI.
//

import SwiftUI

nonisolated struct PasswordOptions {
  var length: Int
  var useLowercase: Bool
  var useUppercase: Bool
  var useDigits: Bool
  var useSymbols: Bool
  var excludeAmbiguous: Bool

  // MARK: - Character Pools

  static let lowercase = Array("abcdefghijklmnopqrstuvwxyz")
  static let uppercase = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
  static let digits = Array("0123456789")
  static let symbols = Array("!@#$%^&*()-_=+[]{};:,.?/")

  static let ambiguous: Set<Character> = ["l", "I", "O", "0", "1"]

  /// Entropy is calculated from its count, so it must not contain duplicates.
  var characterPool: [Character] {
    var pool: [Character] = []
    if useLowercase { pool += Self.lowercase }
    if useUppercase { pool += Self.uppercase }
    if useDigits { pool += Self.digits }
    if useSymbols { pool += Self.symbols }
    if excludeAmbiguous { pool.removeAll { Self.ambiguous.contains($0) } }
    return pool
  }
}

nonisolated enum PasswordStrength {
  case weak, fair, strong

  var label: String {
    switch self {
    case .weak: return "Weak"
    case .fair: return "Fair"
    case .strong: return "Strong"
    }
  }

  var color: Color {
    switch self {
    case .weak: return .red
    case .fair: return .orange
    case .strong: return .green
    }
  }
}
