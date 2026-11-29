/*
 TOTPAccountTests.swift
 PhulcopyTests

 Setup-input parsing, backup-code parsing, localhost detection, duplicates.
*/

import XCTest
@testable import Phulcopy

final class TOTPAccountTests: XCTestCase {
	// MARK: - Parsing

	func testParseBareKeyNormalizesSecret() throws {
		let account = try TOTPAccount.parse("gezd gnbv-gy3tqojq", issuer: "GitHub", accountName: "sam")
		XCTAssertEqual(account.secret, "GEZDGNBVGY3TQOJQ")
		XCTAssertEqual(account.issuer, "GitHub")
		XCTAssertEqual(account.accountName, "sam")
		XCTAssertEqual(account.algorithm, .sha1)
		XCTAssertEqual(account.digits, AppConstants.TOTP.defaultDigits)
		XCTAssertEqual(account.period, AppConstants.TOTP.defaultPeriod)
	}

	func testParseEmptyThrows() {
		XCTAssertThrowsError(try TOTPAccount.parse("   ")) { error in
			XCTAssertEqual(error as? TOTPParseError, .empty)
		}
	}

	func testParseInvalidSecretThrows() {
		XCTAssertThrowsError(try TOTPAccount.parse("01289")) { error in
			XCTAssertEqual(error as? TOTPParseError, .invalidSecret)
		}
	}

	func testParseOTPAUTHURIReadsParameters() throws {
		let uri = "otpauth://totp/GitHub:sam%40example.com?secret=gezdgnbvgy3tqojq&issuer=GitHub&algorithm=SHA256&digits=8&period=60"
		let account = try TOTPAccount.parse(uri)
		XCTAssertEqual(account.issuer, "GitHub") // query parameter wins
		XCTAssertEqual(account.accountName, "sam@example.com")
		XCTAssertEqual(account.secret, "GEZDGNBVGY3TQOJQ")
		XCTAssertEqual(account.algorithm, .sha256)
		XCTAssertEqual(account.digits, 8)
		XCTAssertEqual(account.period, 60)
	}

	func testParseURILabelIssuerUsedWhenQueryMissing() throws {
		let account = try TOTPAccount.parse("otpauth://totp/ACME:alice?secret=GEZDGNBVGY3TQOJQ")
		XCTAssertEqual(account.issuer, "ACME")
		XCTAssertEqual(account.accountName, "alice")
	}

	func testParseNonTOTPURIThrows() {
		XCTAssertThrowsError(try TOTPAccount.parse("otpauth://hotp/x?secret=GEZDGNBVGY3TQOJQ")) { error in
			XCTAssertEqual(error as? TOTPParseError, .unsupportedURI("otpauth://hotp"))
		}
		XCTAssertThrowsError(try TOTPAccount.parse("https://example.com")) { error in
			XCTAssertEqual(error as? TOTPParseError, .invalidSecret)
		}
	}

	func testParseURIInvalidValuesThrow() {
		XCTAssertThrowsError(try TOTPAccount.parse("otpauth://totp/x?secret=GEZDGNBVGY3TQOJQ&algorithm=MD5")) { error in
			XCTAssertEqual(error as? TOTPParseError, .unsupportedAlgorithm("MD5"))
		}
		XCTAssertThrowsError(try TOTPAccount.parse("otpauth://totp/x?secret=GEZDGNBVGY3TQOJQ&digits=5")) { error in
			XCTAssertEqual(error as? TOTPParseError, .invalidDigits)
		}
		XCTAssertThrowsError(try TOTPAccount.parse("otpauth://totp/x?secret=GEZDGNBVGY3TQOJQ&period=0")) { error in
			XCTAssertEqual(error as? TOTPParseError, .invalidPeriod)
		}
	}

	// MARK: - Duplicates

	func testIsDuplicateIsCaseInsensitive() {
		let a = TOTPAccount(issuer: "GitHub", accountName: "Sam", secret: "GEZDGNBVGY3TQOJQ")
		let b = TOTPAccount(issuer: "GITHUB", accountName: "sam", secret: "GEZDGNBVGY3TQOJQ")
		let c = TOTPAccount(issuer: "GitHub", accountName: "Sam", secret: "JBSWY3DPEHPK3PXP")
		XCTAssertTrue(a.isDuplicate(of: b))
		XCTAssertFalse(a.isDuplicate(of: c))
	}

	// MARK: - Backup Codes

	func testParseBackupCodesHandlesFormats() {
		let text = """
		1. abcd-efgh
		2) ijkl-mnop
		qrst-uvwx
		abcd-efgh
		"""
		XCTAssertEqual(TOTPAccount.parseBackupCodes(text), ["abcd-efgh", "ijkl-mnop", "qrst-uvwx"])
		XCTAssertEqual(TOTPAccount.parseBackupCodes("a, b; c"), ["a", "b", "c"])
		XCTAssertEqual(TOTPAccount.parseBackupCodes(""), [])
	}

	func testSetBackupCodesKeepsUsedState() {
		var account = TOTPAccount(issuer: "", accountName: "", secret: "GEZDGNBVGY3TQOJQ")
		account.setBackupCodes(from: "aaaa\nbbbb")
		account.backupCodes[0].isUsed = true
		account.setBackupCodes(from: "aaaa\nbbbb\ncccc")
		XCTAssertEqual(account.backupCodes.map(\.code), ["aaaa", "bbbb", "cccc"])
		XCTAssertTrue(account.backupCodes[0].isUsed)
		XCTAssertFalse(account.backupCodes[1].isUsed)
		XCTAssertEqual(account.unusedBackupCodeCount, 2)
	}

	// MARK: - Localhost Detection

	func testLooksLikeLocalhost() {
		XCTAssertTrue(TOTPAccount.looksLikeLocalhost("admin@localhost"))
		XCTAssertTrue(TOTPAccount.looksLikeLocalhost("api.localhost:3000"))
		XCTAssertTrue(TOTPAccount.looksLikeLocalhost("myservice.local"))
		XCTAssertTrue(TOTPAccount.looksLikeLocalhost("127.0.0.1:8080"))
		XCTAssertTrue(TOTPAccount.looksLikeLocalhost("0.0.0.0"))
		XCTAssertTrue(TOTPAccount.looksLikeLocalhost("::1"))
		XCTAssertFalse(TOTPAccount.looksLikeLocalhost("github.com"))
		XCTAssertFalse(TOTPAccount.looksLikeLocalhost("localhosting.example"))
	}

	// MARK: - Labels

	func testTitleAndSubtitleFallbacks() {
		let labeled = TOTPAccount(issuer: "ACME", accountName: "alice", secret: "GEZDGNBVGY3TQOJQ")
		XCTAssertEqual(labeled.title, "ACME")
		XCTAssertEqual(labeled.subtitle, "alice")

		let unlabeled = TOTPAccount(issuer: "", accountName: "alice", secret: "GEZDGNBVGY3TQOJQ")
		XCTAssertEqual(unlabeled.title, "alice")
		XCTAssertEqual(unlabeled.subtitle, "")
	}

	func testCodableToleratesMissingNewFields() throws {
		let legacy = """
		{"id":"E621E1B8-9C78-4A2A-A442-2B1B1B1B1B1B","issuer":"ACME","accountName":"alice","secret":"GEZDGNBVGY3TQOJQ","algorithm":"SHA1","digits":6,"period":30,"createdAt":790918800.0}
		"""
		let account = try JSONDecoder().decode(TOTPAccount.self, from: Data(legacy.utf8))
		XCTAssertFalse(account.isLocalhost)
		XCTAssertTrue(account.backupCodes.isEmpty)

		let round = try JSONDecoder().decode(TOTPAccount.self, from: JSONEncoder().encode(account))
		XCTAssertEqual(round, account)
	}
}
