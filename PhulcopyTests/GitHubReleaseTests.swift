/*
 GitHubReleaseTests.swift
 PhulcopyTests

 Release decoding and the checksum the updater verifies against.
*/

import XCTest
@testable import Phulcopy

final class GitHubReleaseTests: XCTestCase {
	private let hex = String(repeating: "ab", count: 32)

	private func release(digestField: String) throws -> GitHubRelease {
		let json = """
		{"tag_name":"v1.2.3","html_url":"https://example.com","assets":[
		{"name":"notes.txt","browser_download_url":"https://example.com/notes.txt"},
		{"name":"Phulcopy.dmg","browser_download_url":"https://example.com/Phulcopy.dmg"\(digestField)}]}
		"""
		return try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
	}

	func testDecodesTagAndDMGChecksum() throws {
		let release = try release(digestField: #","digest":"sha256:\#(hex)""#)
		XCTAssertEqual(release.version, "1.2.3")
		XCTAssertEqual(release.dmgAsset?.name, "Phulcopy.dmg")
		XCTAssertEqual(release.dmgAsset?.sha256, hex)
	}

	func testChecksumIsLowercased() throws {
		let release = try release(digestField: #","digest":"sha256:\#(hex.uppercased())""#)
		XCTAssertEqual(release.dmgAsset?.sha256, hex)
	}

	func testUnusableDigestsHaveNoChecksum() throws {
		let fields = ["", #","digest":null"#, #","digest":"sha512:\#(hex)""#, #","digest":"sha256:abc""#, #","digest":"\#(hex)""#]
		for field in fields {
			XCTAssertNil(try release(digestField: field).dmgAsset?.sha256, field)
		}
	}
}
