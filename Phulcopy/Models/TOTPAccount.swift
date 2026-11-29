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
	/// Normalized Base32 (uppercase, no spaces/padding). Validated on creation.
	var secret: String
	var algorithm: Algorithm = .sha1
	var digits: Int = AppConstants.TOTP.defaultDigits
	var period: Int = AppConstants.TOTP.defaultPeriod
	var createdAt = Date()
	/// Shown under the Localhost segment (local/dev services) instead of Others.
	var isLocalhost = false
	/// Single-use recovery codes, in the order the site issued them.
	var backupCodes: [BackupCode] = []

	var unusedBackupCodeCount: Int {
		backupCodes.filter { !$0.isUsed }.count
	}

	/// Primary label: issuer when present, else the account name.
	var title: String {
		issuer.isEmpty ? (accountName.isEmpty ? "Untitled" : accountName) : issuer
	}

	/// Secondary label; empty when it would just repeat `title`.
	var subtitle: String {
		issuer.isEmpty ? "" : accountName
	}

	/// Text the Authenticator tab's fuzzy search matches against.
	var searchText: String {
		[issuer, accountName].filter { !$0.isEmpty }.joined(separator: " ")
	}

	/// Two accounts are the same 2FA credential when the secret and labels match.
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
	/* Accepts codes the way sites display them: one per line or comma/semicolon
	   separated, optionally numbered ("1. abcd-efgh", "2) ..."). Spaces inside a
	   code are kept since some providers group digits. Duplicates are dropped. */
	static func parseBackupCodes(_ text: String) -> [String] {
		var seen = Set<String>()
		return text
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

	/// Replaces the backup codes from editable text, keeping the used state of
	/// codes that survive the edit.
	mutating func setBackupCodes(from text: String) {
		let previous = Dictionary(backupCodes.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
		backupCodes = Self.parseBackupCodes(text).map { previous[$0] ?? BackupCode(code: $0) }
	}

	/// Codes as editable text, one per line.
	var backupCodesText: String {
		backupCodes.map(\.code).joined(separator: "\n")
	}
}

// MARK: - Localhost Detection

nonisolated extension TOTPAccount {
	/// Heuristic for local/dev services: a token in `text` that is `localhost`,
	/// a `*.localhost` / `*.local` name, a loopback address or `0.0.0.0`
	/// (an optional `:port` is ignored). Matches `admin@localhost` too.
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
	/// Builds an account from pasted text: either an `otpauth://totp/...` URI
	/// or a bare Base32 setup key (spaces, dashes and `=` padding tolerated).
	/// Labels from a URI take precedence only where the caller passes none.
	static func parse(_ input: String, issuer: String = "", accountName: String = "") throws -> TOTPAccount {
		let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { throw TOTPParseError.empty }

		if trimmed.lowercased().hasPrefix("otpauth") {
			var account = try parseURI(trimmed)
			let issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
			let accountName = accountName.trimmingCharacters(in: .whitespacesAndNewlines)
			if !issuer.isEmpty { account.issuer = issuer }
			if !accountName.isEmpty { account.accountName = accountName }
			return account
		}

		let secret = Base32.normalize(trimmed)
		guard Base32.decode(secret) != nil else { throw TOTPParseError.invalidSecret }
		return TOTPAccount(
			issuer: issuer.trimmingCharacters(in: .whitespacesAndNewlines),
			accountName: accountName.trimmingCharacters(in: .whitespacesAndNewlines),
			secret: secret
		)
	}

	/* Key URI format (Google Authenticator wiki):
	   otpauth://totp/Issuer:account?secret=BASE32&issuer=Issuer&algorithm=SHA1&digits=6&period=30
	   The `issuer` query parameter wins over the label prefix when both exist. */
	private static func parseURI(_ uri: String) throws -> TOTPAccount {
		guard let components = URLComponents(string: uri),
		      let scheme = components.scheme?.lowercased() else {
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

		// `path` is already percent-decoded; strip the leading "/".
		let label = String(components.path.drop(while: { $0 == "/" }))
		var labelIssuer = ""
		var accountName = label
		if let colon = label.firstIndex(of: ":") {
			labelIssuer = String(label[..<colon])
			accountName = String(label[label.index(after: colon)...])
		}

		var account = TOTPAccount(
			issuer: (query["issuer"] ?? labelIssuer).trimmingCharacters(in: .whitespaces),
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
