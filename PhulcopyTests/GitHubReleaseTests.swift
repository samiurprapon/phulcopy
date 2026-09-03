/*
 GitHubReleaseTests.swift
 Phulcopy

 Version comparison, DMG asset selection, and GitHub API JSON decoding.
*/

import XCTest
@testable import Phulcopy

@MainActor
final class GitHubReleaseTests: XCTestCase {

	private func release(
		tag: String,
		assets: [GitHubAsset] = []
	) -> GitHubRelease {
		GitHubRelease(
			tagName: tag,
			htmlUrl: "https://github.com/samiurprapon/Phulcopy/releases/tag/\(tag)",
			assets: assets
		)
	}

	private func asset(_ name: String) -> GitHubAsset {
		GitHubAsset(
			name: name,
			browserDownloadUrl: URL(string: "https://example.com/\(name)")!
		)
	}

	// MARK: - version

	func testVersionStripsLeadingV() {
		XCTAssertEqual(release(tag: "v0.7.0").version, "0.7.0")
		XCTAssertEqual(release(tag: "0.7.0").version, "0.7.0")
	}

	// MARK: - isNewerThan

	func testNewerPatchIsNewer() {
		XCTAssertTrue(release(tag: "v0.7.0").isNewerThan("0.6.3"))
	}

	func testEqualVersionIsNotNewer() {
		XCTAssertFalse(release(tag: "v0.6.3").isNewerThan("0.6.3"))
	}

	func testOlderVersionIsNotNewer() {
		XCTAssertFalse(release(tag: "v0.6.2").isNewerThan("0.6.3"))
	}

	func testPreReleaseSuffixIgnoredWhenNewer() {
		XCTAssertTrue(release(tag: "0.7.0-beta").isNewerThan("0.6.3"))
	}

	func testPreReleaseNotNewerThanItsBase() {
		// Suffix stripped before compare: "0.7.0-beta" == "0.7.0".
		XCTAssertFalse(release(tag: "0.7.0-beta").isNewerThan("0.7.0"))
	}

	func testNumericCompareNotLexicographic() {
		XCTAssertTrue(release(tag: "1.10.0").isNewerThan("1.9.0"))
		XCTAssertFalse(release(tag: "1.9.0").isNewerThan("1.10.0"))
	}

	func testMissingComponentsCountAsZeroWhenNewer() {
		XCTAssertTrue(release(tag: "1.0.1").isNewerThan("1.0"))
	}

	func testMissingComponentsCountAsZeroWhenOlder() {
		XCTAssertFalse(release(tag: "1.0").isNewerThan("1.0.1"))
	}

	func testFourthVersionComponentCompared() {
		XCTAssertTrue(release(tag: "1.0.0.1").isNewerThan("1.0"))
	}

	// MARK: - dmgAssetUrl

	func testDmgAssetUrlPicksFirstDmg() {
		let release = self.release(tag: "v0.7.0", assets: [asset("Phulcopy.zip"), asset("Phulcopy.dmg")])
		XCTAssertEqual(release.dmgAssetUrl?.lastPathComponent, "Phulcopy.dmg")
	}

	func testDmgAssetUrlNilWhenNoDmgAsset() {
		XCTAssertNil(release(tag: "v0.7.0", assets: [asset("Phulcopy.zip")]).dmgAssetUrl)
		XCTAssertNil(release(tag: "v0.7.0").dmgAssetUrl)
	}

	// MARK: - Codable

	func testDecodesGitHubAPIJSONShape() throws {
		let json = """
		{
		  "tag_name": "v0.7.0",
		  "html_url": "https://github.com/samiurprapon/Phulcopy/releases/tag/v0.7.0",
		  "assets": [
		    {"name": "Phulcopy.zip", "browser_download_url": "https://example.com/Phulcopy.zip"},
		    {"name": "Phulcopy.dmg", "browser_download_url": "https://example.com/Phulcopy.dmg"}
		  ]
		}
		"""
		let decoded = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
		XCTAssertEqual(decoded.tagName, "v0.7.0")
		XCTAssertEqual(decoded.assets.count, 2)
		XCTAssertEqual(decoded.dmgAssetUrl?.lastPathComponent, "Phulcopy.dmg")
		XCTAssertTrue(decoded.isNewerThan("0.6.3"))
	}
}
