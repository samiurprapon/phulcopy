/*
 TOTPAccount.swift
 Phulcopy

 A 2FA account (RFC 6238 TOTP) plus parsing of text-based setup input.
*/

import Foundation

nonisolated struct TOTPAccount: Codable, Identifiable, Equatable, Sendable {
  enum Algorithm: String, Codable, CaseIterable, Sendable {
    case sha1 = "SHA1"
    case sha256 = "SHA256"
    case sha512 = "SHA512"
  }

  var id = UUID()
  var issuer: String
  var accountName: String
  /// Base32, already normalized and validated.
  var secret: String
  var algorithm: Algorithm = .sha1
  var digits: Int = AppConstants.TOTP.defaultDigits
  var period: Int = AppConstants.TOTP.defaultPeriod
  var createdAt = Date()
  var isLocalhost = false
  var backupCodes: [BackupCode] = []

  var unusedBackupCodeCount: Int {
    backupCodes.filter { !$0.isUsed }.count
  }

  var title: String {
    issuer.isEmpty ? (accountName.isEmpty ? "Untitled" : accountName) : issuer
  }

  /// Empty when it would repeat `title`.
  var subtitle: String {
    issuer.isEmpty ? "" : accountName
  }

  var searchText: String {
    [issuer, accountName].filter { !$0.isEmpty }.joined(separator: " ")
  }

  /// The same secret with different labels isn't a duplicate.
  func isDuplicate(of other: TOTPAccount) -> Bool {
    secret == other.secret
      && issuer.caseInsensitiveCompare(other.issuer) == .orderedSame
      && accountName.caseInsensitiveCompare(other.accountName) == .orderedSame
  }
}

// MARK: - Backup Codes

nonisolated struct BackupCode: Codable, Identifiable, Equatable, Sendable {
  var id = UUID()
  var code: String
  var isUsed = false
}

nonisolated extension TOTPAccount {
  /// Splits on lines, commas and semicolons, and drops numbering ("1.", "2)") and
  /// duplicates. Keeps spaces inside a code, because some sites group the digits.
  static func parseBackupCodes(_ text: String) -> [String] {
    var seen = Set<String>()
    return
      text
      .split(whereSeparator: { $0.isNewline || $0 == "," || $0 == ";" })
      .map { line -> String in
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let range = trimmed.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) else {
          return trimmed
        }
        return String(trimmed[range.upperBound...])
      }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  /// Codes that stay in the text keep their used state.
  mutating func setBackupCodes(from text: String) {
    let previous = Dictionary(backupCodes.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
    backupCodes = Self.parseBackupCodes(text).map { previous[$0] ?? BackupCode(code: $0) }
  }

  var backupCodesText: String {
    backupCodes.map(\.code).joined(separator: "\n")
  }
}

// MARK: - Localhost Detection

nonisolated extension TOTPAccount {
  /// Whether `text` contains `localhost`, a `*.localhost` or `*.local` name, a
  /// loopback address or `0.0.0.0`. Also matches `admin@localhost` and ports.
  static func looksLikeLocalhost(_ text: String) -> Bool {
    let tokens = text.lowercased().split { !($0.isLetter || $0.isNumber || ".-:".contains($0)) }
    return tokens.contains { token in
      if token == "::1" { return true }
      let host = token.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
      return host == "localhost"
        || host.hasSuffix(".localhost")
        || host.hasSuffix(".local")
        || host.hasPrefix("127.")
        || host == "0.0.0.0"
    }
  }
}

// MARK: - Decoding

nonisolated extension TOTPAccount {
  private enum CodingKeys: String, CodingKey {
    case id, issuer, accountName, secret, algorithm, digits, period, createdAt, isLocalhost, backupCodes
  }

  /// Tolerates items saved before `isLocalhost` / `backupCodes` existed.
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(UUID.self, forKey: .id)
    issuer = try container.decode(String.self, forKey: .issuer)
    accountName = try container.decode(String.self, forKey: .accountName)
    secret = try container.decode(String.self, forKey: .secret)
    algorithm = try container.decode(Algorithm.self, forKey: .algorithm)
    digits = try container.decode(Int.self, forKey: .digits)
    period = try container.decode(Int.self, forKey: .period)
    createdAt = try container.decode(Date.self, forKey: .createdAt)
    isLocalhost = try container.decodeIfPresent(Bool.self, forKey: .isLocalhost) ?? false
    backupCodes = try container.decodeIfPresent([BackupCode].self, forKey: .backupCodes) ?? []
  }
}

// MARK: - Text Input Parsing

nonisolated enum TOTPParseError: LocalizedError, Equatable {
  case empty
  case invalidSecret
  case unsupportedURI(String)
  case unsupportedAlgorithm(String)
  case invalidDigits
  case invalidPeriod

  var errorDescription: String? {
    switch self {
    case .empty:
      return "Enter a setup key or an otpauth:// link."
    case .invalidSecret:
      return "Setup key is not valid Base32 (letters A–Z and digits 2–7)."
    case .unsupportedURI(let kind):
      return "\(kind) links are not supported. Use a TOTP setup key or otpauth://totp link."
    case .unsupportedAlgorithm(let name):
      return "Unsupported algorithm \"\(name)\". Use SHA1, SHA256 or SHA512."
    case .invalidDigits:
      return "Digits must be between 6 and 8."
    case .invalidPeriod:
      return "Period must be a positive number of seconds."
    }
  }
}

nonisolated extension TOTPAccount {
  /// Recognizes `otpauth://...` and related `otpauth-...` URIs without
  /// misclassifying valid Base32 secrets that happen to start with "OTPAUTH".
  static func looksLikeURI(_ trimmed: String) -> Bool {
    let lower = trimmed.lowercased()
    return lower.hasPrefix("otpauth:") || lower.hasPrefix("otpauth-")
  }

  /// Accepts an `otpauth://totp/...` URI or a Base32 setup key. `issuer` and
  /// `accountName` win over the labels in the URI, even when empty; `nil` keeps the label.
  static func parse(_ input: String, issuer: String? = nil, accountName: String? = nil) throws -> TOTPAccount {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw TOTPParseError.empty }
    let issuer = issuer?.trimmingCharacters(in: .whitespacesAndNewlines)
    let accountName = accountName?.trimmingCharacters(in: .whitespacesAndNewlines)

    if looksLikeURI(trimmed) {
      var account = try parseURI(trimmed)
      if let issuer { account.issuer = issuer }
      if let accountName { account.accountName = accountName }
      return account
    }

    let secret = Base32.normalize(trimmed)
    guard Base32.decode(secret) != nil else { throw TOTPParseError.invalidSecret }
    return TOTPAccount(
      issuer: issuer ?? "",
      accountName: accountName ?? "",
      secret: secret
    )
  }

  /* Key URI format (Google Authenticator wiki):
     otpauth://totp/Issuer:account?secret=BASE32&issuer=Issuer&algorithm=SHA1&digits=6&period=30
     The `issuer` query parameter wins over the label prefix when both exist. */
  private static func parseURI(_ uri: String) throws -> TOTPAccount {
    guard let components = URLComponents(string: uri),
      let scheme = components.scheme?.lowercased()
    else {
      throw TOTPParseError.invalidSecret
    }
    guard scheme == "otpauth" else {
      throw TOTPParseError.unsupportedURI(scheme)
    }
    let type = components.host?.lowercased() ?? ""
    guard type == "totp" else {
      throw TOTPParseError.unsupportedURI(type.isEmpty ? "This" : "otpauth://\(type)")
    }

    var query: [String: String] = [:]
    for item in components.queryItems ?? [] {
      query[item.name.lowercased()] = item.value ?? ""
    }

    let secret = Base32.normalize(query["secret"] ?? "")
    guard Base32.decode(secret) != nil else { throw TOTPParseError.invalidSecret }

    // `path` is already percent-decoded.
    let label = String(components.path.drop(while: { $0 == "/" }))
    var labelIssuer = ""
    var accountName = label
    if let colon = label.firstIndex(of: ":") {
      labelIssuer = String(label[..<colon])
      accountName = String(label[label.index(after: colon)...])
    }

    let queryIssuer = query["issuer"]?.trimmingCharacters(in: .whitespaces) ?? ""
    let resolvedIssuer = queryIssuer.isEmpty ? labelIssuer.trimmingCharacters(in: .whitespaces) : queryIssuer

    var account = TOTPAccount(
      issuer: resolvedIssuer,
      accountName: accountName.trimmingCharacters(in: .whitespaces),
      secret: secret
    )

    if let raw = query["algorithm"], !raw.isEmpty {
      guard let algorithm = Algorithm(rawValue: raw.uppercased()) else {
        throw TOTPParseError.unsupportedAlgorithm(raw)
      }
      account.algorithm = algorithm
    }
    if let raw = query["digits"], !raw.isEmpty {
      guard let digits = Int(raw), AppConstants.TOTP.allowedDigits.contains(digits) else {
        throw TOTPParseError.invalidDigits
      }
      account.digits = digits
    }
    if let raw = query["period"], !raw.isEmpty {
      guard let period = Int(raw), period > 0 else { throw TOTPParseError.invalidPeriod }
      account.period = period
    }
    return account
  }
}
