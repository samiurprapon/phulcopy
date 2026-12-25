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
    let fields = [
      "", #","digest":null"#, #","digest":"sha512:\#(hex)""#, #","digest":"sha256:abc""#, #","digest":"\#(hex)""#,
    ]
    for field in fields {
      XCTAssertNil(try release(digestField: field).dmgAsset?.sha256, field)
    }
  }

  func testVersionComparisonHandlesEmptyDashAndSuffixTagsWithoutCrashing() {
    XCTAssertFalse(GitHubRelease(tagName: "", htmlUrl: "", assets: []).isNewerThan("1.0.0"))
    XCTAssertFalse(GitHubRelease(tagName: "v", htmlUrl: "", assets: []).isNewerThan("1.0.0"))
    XCTAssertFalse(GitHubRelease(tagName: "---", htmlUrl: "", assets: []).isNewerThan("1.0.0"))
    XCTAssertFalse(GitHubRelease(tagName: "v1.2rc1", htmlUrl: "", assets: []).isNewerThan("1.20.0"))
    XCTAssertTrue(GitHubRelease(tagName: "V2.0.0", htmlUrl: "", assets: []).isNewerThan("1.9.9"))
  }

  @MainActor
  func testValidatedHTTPSURLRejectsInvalidAndNonHTTPS() {
    XCTAssertEqual(
      UpdateService.validatedHTTPSURL(from: "https://github.com/samiurprapon/Phulcopy/releases/tag/v1.0.0")?
        .absoluteString,
      "https://github.com/samiurprapon/Phulcopy/releases/tag/v1.0.0"
    )
    XCTAssertNil(UpdateService.validatedHTTPSURL(from: ""))
    XCTAssertNil(UpdateService.validatedHTTPSURL(from: "not a url"))
    XCTAssertNil(UpdateService.validatedHTTPSURL(from: "file:///etc/passwd"))
    XCTAssertNil(UpdateService.validatedHTTPSURL(from: "http://example.com/Phulcopy.dmg"))
    XCTAssertNil(UpdateService.validatedHTTPSURL(from: "https://"))
  }
}
