/*
 UpdateService.swift
 Phulcopy

 Service for handling app updates from GitHub releases
*/

import AppKit
import CryptoKit
import Observation

@Observable
final class UpdateService {
  // MARK: - State

  var isChecking = false
  var isDownloading = false
  var latestRelease: GitHubRelease?
  var updateAvailable: Bool = false
  var downloadProgress: Double = 0.0
  var statusMessage: String = ""

  @ObservationIgnored private let session: URLSession
  @ObservationIgnored private let downloadDirectory: URL
  @ObservationIgnored private let openURL: @MainActor (URL) -> Void

  init(
    session: URLSession = .shared,
    downloadDirectory: URL = FileManager.default.temporaryDirectory,
    openURL: @escaping @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }
  ) {
    self.session = session
    self.downloadDirectory = downloadDirectory
    self.openURL = openURL
  }

  // MARK: - Public Methods

  /// Publishes `latestRelease`/`updateAvailable`; throws on network/API failure.
  func checkForUpdates() async throws {
    guard !isChecking else { return }
    isChecking = true
    statusMessage = "Checking for updates..."

    do {
      let release = try await fetchLatestRelease()

      latestRelease = release
      updateAvailable = release.isNewerThan(AppConstants.appVersion)
      isChecking = false

      if updateAvailable {
        statusMessage = "Version \(release.version) is available!"
      } else {
        statusMessage = "You're using the latest version."
      }
    } catch {
      isChecking = false
      statusMessage = "Failed to check for updates: \(getUserFriendlyErrorMessage(for: error))"
      throw error
    }
  }

  /// Never opens a DMG whose checksum can't be verified.
  func downloadAndInstallUpdate() async {
    guard !isDownloading else { return }
    isDownloading = true
    downloadProgress = 0.0
    var destinationURL: URL?

    do {
      if latestRelease == nil {
        try await checkForUpdates()
      }

      guard let release = latestRelease else {
        throw UpdateError.noReleaseFound
      }
      guard let dmgAsset = release.dmgAsset else {
        throw UpdateError.noDMGAsset
      }
      guard let expectedChecksum = dmgAsset.sha256 else {
        throw UpdateError.missingChecksum
      }
      let dmgUrl = dmgAsset.browserDownloadUrl
      guard Self.isValidHTTPSURL(dmgUrl) else {
        throw UpdateError.invalidResponse
      }

      statusMessage = "Downloading update..."

      let fileName = Self.safeDownloadFileName(from: dmgUrl)
      let targetURL = downloadDirectory.appendingPathComponent(fileName)
      destinationURL = targetURL
      try? FileManager.default.removeItem(at: targetURL)
      let checksum = try await downloadFile(from: dmgUrl, to: targetURL, session: session)
      guard checksum == expectedChecksum else {
        throw UpdateError.checksumMismatch
      }

      isDownloading = false
      downloadProgress = 1.0
      openURL(targetURL)
      statusMessage = "DMG opened. Please drag the app to Applications."
    } catch {
      if let destinationURL {
        try? FileManager.default.removeItem(at: destinationURL)
      }
      isDownloading = false
      statusMessage = "Update failed: \(getUserFriendlyErrorMessage(for: error))"
    }
  }

  /// Accepts only `https://` URLs with a non-empty host.
  nonisolated static func validatedHTTPSURL(from string: String) -> URL? {
    guard let url = URL(string: string), isValidHTTPSURL(url) else { return nil }
    return url
  }

  nonisolated static func isValidHTTPSURL(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == "https",
      let host = url.host,
      !host.isEmpty
    else { return false }
    return true
  }

  nonisolated static func safeDownloadFileName(from url: URL) -> String {
    let name = url.lastPathComponent
    guard !name.isEmpty,
      name != ".",
      name != "..",
      !name.contains("/"),
      name.lowercased().hasSuffix(".dmg")
    else {
      return "Phulcopy-update.dmg"
    }
    return name
  }

  /// Returns the next progress value to publish in 1% steps, clamped to `1.0`, or
  /// `nil` when no update is needed (including once `1.0` has already been reported).
  nonisolated static func nextReportedProgress(
    totalBytes: Int64,
    expectedBytes: Int64,
    lastReported: Double
  ) -> Double? {
    guard expectedBytes > 0, lastReported < 1.0 else { return nil }
    let progress = min(Double(totalBytes) / Double(expectedBytes), 1.0)
    guard progress - lastReported >= 0.01 || progress >= 1.0 else { return nil }
    return progress
  }

  func openReleasePage() {
    let target =
      latestRelease.flatMap { Self.validatedHTTPSURL(from: $0.htmlUrl) }
      ?? Self.validatedHTTPSURL(from: AppConstants.URLs.gitHubLatestRelease)
    if let target {
      openURL(target)
    }
  }

  // MARK: - Private Methods

  private func fetchLatestRelease() async throws -> GitHubRelease {
    let urlString = AppConstants.URLs.gitHubLatestReleaseAPI

    guard let url = URL(string: urlString) else {
      throw UpdateError.invalidResponse
    }

    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
    request.setValue("\(AppConstants.appName)/\(AppConstants.appVersion)", forHTTPHeaderField: "User-Agent")

    let (data, response) = try await session.data(for: request)

    guard let httpResponse = response as? HTTPURLResponse else {
      throw UpdateError.invalidResponse
    }

    guard httpResponse.statusCode == 200 else {
      throw UpdateError.invalidResponse
    }

    do {
      let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
      return release
    } catch {
      throw UpdateError.invalidResponse
    }
  }

  /// Returns the lowercase hex SHA-256 of the bytes written. `@concurrent` keeps the
  /// per-byte loop off the main actor.
  @concurrent private func downloadFile(
    from url: URL,
    to destinationURL: URL,
    session: URLSession
  ) async throws -> String {
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue("\(AppConstants.appName)/\(AppConstants.appVersion)", forHTTPHeaderField: "User-Agent")

    let (bytes, response) = try await session.bytes(for: request)

    guard let httpResponse = response as? HTTPURLResponse,
      httpResponse.statusCode == 200
    else {
      throw UpdateError.downloadFailed(URLError(.badServerResponse))
    }

    let expectedBytes = httpResponse.expectedContentLength

    FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
    let fileHandle = try FileHandle(forWritingTo: destinationURL)

    defer {
      try? fileHandle.close()
    }

    var totalBytes: Int64 = 0
    var lastProgress: Double = 0
    var buffer = Data(capacity: AppConstants.Update.downloadBufferSize)
    var hasher = SHA256()

    for try await byte in bytes {
      buffer.append(byte)
      totalBytes += 1

      if buffer.count >= AppConstants.Update.downloadBufferSize {
        try fileHandle.write(contentsOf: buffer)
        hasher.update(data: buffer)
        buffer.removeAll(keepingCapacity: true)
      }

      if let nextProgress = Self.nextReportedProgress(
        totalBytes: totalBytes,
        expectedBytes: expectedBytes,
        lastReported: lastProgress
      ) {
        lastProgress = nextProgress
        await MainActor.run { self.downloadProgress = nextProgress }
      }
    }

    if !buffer.isEmpty {
      try fileHandle.write(contentsOf: buffer)
      hasher.update(data: buffer)
    }

    try fileHandle.close()
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  private func getUserFriendlyErrorMessage(for error: any Error) -> String {
    let nsError = error as NSError

    if nsError.domain == NSURLErrorDomain {
      switch nsError.code {
      case NSURLErrorNotConnectedToInternet,
        NSURLErrorNetworkConnectionLost,
        NSURLErrorCannotConnectToHost:
        return "No internet connection. Please check your network settings and try again."
      case NSURLErrorTimedOut:
        return "Request timed out. Please try again."
      case NSURLErrorCannotFindHost,
        NSURLErrorDNSLookupFailed:
        return "Unable to reach update server. Please try again later."
      default:
        return "Network error occurred. Please check your connection."
      }
    }

    if let updateError = error as? UpdateError {
      return updateError.errorDescription ?? "An unknown error occurred."
    }

    return error.localizedDescription
  }
}
