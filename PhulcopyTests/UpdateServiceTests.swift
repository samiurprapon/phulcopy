/*
 UpdateServiceTests.swift
 PhulcopyTests

 Progress throttling, filename sanitization, error reporting, partial-file
 cleanup, and re-entrancy guards for UpdateService.
*/

import CryptoKit
import Foundation
import XCTest

@testable import Phulcopy

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let handler = Self.handler else {
      client?.urlProtocol(self, didFailWithError: URLError(.unknown))
      return
    }
    do {
      let (response, data) = try handler(request)
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      if !data.isEmpty {
        client?.urlProtocol(self, didLoad: data)
      }
      client?.urlProtocolDidFinishLoading(self)
    } catch {
      client?.urlProtocol(self, didFailWithError: error)
    }
  }

  override func stopLoading() {}
}

@MainActor
final class UpdateServiceTests: XCTestCase {
  private var tempDir: URL!

  override func setUp() async throws {
    try await super.setUp()
    tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
      "UpdateServiceTests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
  }

  override func tearDown() async throws {
    StubURLProtocol.handler = nil
    try? FileManager.default.removeItem(at: tempDir)
    try await super.tearDown()
  }

  private func makeSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [StubURLProtocol.self]
    return URLSession(configuration: config)
  }

  func testNextReportedProgressClampsAndStopsAfter100Percent() {
    XCTAssertNil(UpdateService.nextReportedProgress(totalBytes: 5, expectedBytes: 1000, lastReported: 0.0))
    XCTAssertEqual(UpdateService.nextReportedProgress(totalBytes: 10, expectedBytes: 1000, lastReported: 0.0), 0.01)
    XCTAssertEqual(
      UpdateService.nextReportedProgress(totalBytes: 1000, expectedBytes: 1000, lastReported: 0.99), 1.0)
    // Oversized stream (more bytes than Content-Length) must clamp to 1.0 once and then stop reporting.
    XCTAssertEqual(
      UpdateService.nextReportedProgress(totalBytes: 1500, expectedBytes: 1000, lastReported: 0.5), 1.0)
    XCTAssertNil(UpdateService.nextReportedProgress(totalBytes: 1501, expectedBytes: 1000, lastReported: 1.0))
    XCTAssertNil(UpdateService.nextReportedProgress(totalBytes: 2000, expectedBytes: 1000, lastReported: 1.0))
  }

  func testSafeDownloadFileNameRejectsUnsafeComponents() throws {
    XCTAssertEqual(
      UpdateService.safeDownloadFileName(
        from: try XCTUnwrap(URL(string: "https://example.com/releases/Phulcopy-1.2.3.dmg"))),
      "Phulcopy-1.2.3.dmg"
    )
    XCTAssertEqual(
      UpdateService.safeDownloadFileName(from: try XCTUnwrap(URL(string: "https://example.com"))),
      "Phulcopy-update.dmg"
    )
    XCTAssertEqual(
      UpdateService.safeDownloadFileName(from: try XCTUnwrap(URL(string: "https://example.com/.."))),
      "Phulcopy-update.dmg"
    )
    XCTAssertEqual(
      UpdateService.safeDownloadFileName(from: try XCTUnwrap(URL(string: "https://example.com/notes.txt"))),
      "Phulcopy-update.dmg"
    )
  }

  func testCheckForUpdatesReportsServerErrorInsteadOfConnectionMessage() async {
    StubURLProtocol.handler = { request in
      let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
      return (response, Data())
    }

    let service = UpdateService(session: makeSession(), downloadDirectory: tempDir)
    do {
      try await service.checkForUpdates()
      XCTFail("Expected HTTP 404 to throw")
    } catch {
      XCTAssertTrue(
        service.statusMessage.contains("Invalid response"),
        "Expected specific error message, got: \(service.statusMessage)"
      )
    }
  }

  func testFailedDownloadDeletesPartialFile() async throws {
    let dmgURL = try XCTUnwrap(URL(string: "https://example.com/Phulcopy-9.9.9.dmg"))
    let hash = SHA256.hash(data: Data("real".utf8)).map { String(format: "%02x", $0) }.joined()
    let service = UpdateService(session: makeSession(), downloadDirectory: tempDir)
    service.latestRelease = GitHubRelease(
      tagName: "v9.9.9",
      htmlUrl: "https://github.com/samiurprapon/Phulcopy/releases/tag/v9.9.9",
      assets: [GitHubAsset(name: "Phulcopy-9.9.9.dmg", browserDownloadUrl: dmgURL, digest: "sha256:\(hash)")]
    )

    // Pre-create a stale file and return HTTP 500 so download fails before checksum check.
    let destination = tempDir.appendingPathComponent("Phulcopy-9.9.9.dmg")
    try Data("partial".utf8).write(to: destination)
    StubURLProtocol.handler = { request in
      let response = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
      return (response, Data())
    }

    await service.downloadAndInstallUpdate()
    XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    XCTAssertFalse(service.isDownloading)
  }

  func testConcurrentDownloadCallIsIgnored() async throws {
    let payload = Data("fake dmg payload".utf8)
    let hash = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    let dmgURL = try XCTUnwrap(URL(string: "https://example.com/Phulcopy-9.9.9.dmg"))

    nonisolated(unsafe) var requestCount = 0
    StubURLProtocol.handler = { request in
      requestCount += 1
      let response = HTTPURLResponse(
        url: request.url!, statusCode: 200, httpVersion: nil,
        headerFields: ["Content-Length": "\(payload.count)"])!
      return (response, payload)
    }

    var openedURLs: [URL] = []
    let service = UpdateService(
      session: makeSession(), downloadDirectory: tempDir, openURL: { openedURLs.append($0) })
    service.latestRelease = GitHubRelease(
      tagName: "v9.9.9",
      htmlUrl: "https://github.com/samiurprapon/Phulcopy/releases/tag/v9.9.9",
      assets: [GitHubAsset(name: "Phulcopy-9.9.9.dmg", browserDownloadUrl: dmgURL, digest: "sha256:\(hash)")]
    )

    async let first: Void = service.downloadAndInstallUpdate()
    async let second: Void = service.downloadAndInstallUpdate()
    _ = await (first, second)

    XCTAssertEqual(requestCount, 1, "Second concurrent download must be ignored")
    XCTAssertEqual(openedURLs.count, 1)
  }
}
