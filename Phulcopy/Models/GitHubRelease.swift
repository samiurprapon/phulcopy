//
//  GitHubRelease.swift
//  Phulcopy
//
//  GitHub Release model for update checking
//

import Foundation

nonisolated struct GitHubRelease: Codable, Equatable {
  let tagName: String
  let htmlUrl: String
  let assets: [GitHubAsset]

  /// Tag name without a leading "v" or "V".
  var version: String {
    if tagName.first == "v" || tagName.first == "V" {
      return String(tagName.dropFirst())
    }
    return tagName
  }

  var dmgAsset: GitHubAsset? {
    assets.first { $0.name.hasSuffix(".dmg") }
  }

  /// Ignores pre-release suffixes, so "1.2-beta" and "1.2" count as the same version.
  func isNewerThan(_ currentVersion: String) -> Bool {
    compareVersions(version, currentVersion) == .orderedDescending
  }

  private func compareVersions(_ v1: String, _ v2: String) -> ComparisonResult {
    let v1Components = parseVersion(v1)
    let v2Components = parseVersion(v2)

    for i in 0..<max(v1Components.count, v2Components.count) {
      let c1 = i < v1Components.count ? v1Components[i] : 0
      let c2 = i < v2Components.count ? v2Components[i] : 0

      if c1 > c2 {
        return .orderedDescending
      } else if c1 < c2 {
        return .orderedAscending
      }
    }

    return .orderedSame
  }

  private func parseVersion(_ version: String) -> [Int] {
    guard let cleanVersion = version.split(separator: "-", maxSplits: 1).first else {
      return []
    }

    return cleanVersion.split(separator: ".").compactMap { component in
      let digits = component.prefix(while: \.isNumber)
      return digits.isEmpty ? nil : Int(digits)
    }
  }

  enum CodingKeys: String, CodingKey {
    case assets
    case tagName = "tag_name"
    case htmlUrl = "html_url"
  }
}

nonisolated struct GitHubAsset: Codable, Equatable {
  let name: String
  let browserDownloadUrl: URL
  /// `<algorithm>:<hex>`, computed by GitHub at upload; absent on old assets.
  let digest: String?

  /// Lowercase hex. `nil` when the digest is missing, malformed or uses another algorithm.
  var sha256: String? {
    let prefix = "sha256:"
    guard let digest = digest?.lowercased(), digest.hasPrefix(prefix) else { return nil }
    let hex = digest.dropFirst(prefix.count)
    guard hex.count == 64, hex.allSatisfy(\.isHexDigit) else { return nil }
    return String(hex)
  }

  enum CodingKeys: String, CodingKey {
    case name, digest
    case browserDownloadUrl = "browser_download_url"
  }
}

nonisolated enum UpdateError: LocalizedError {
  case invalidResponse
  case noReleaseFound
  case noDMGAsset
  case missingChecksum
  case checksumMismatch
  case downloadFailed(any Error)

  var errorDescription: String? {
    switch self {
    case .invalidResponse:
      return "Invalid response from GitHub API"
    case .noReleaseFound:
      return "No releases found"
    case .noDMGAsset:
      return "No DMG file found in release"
    case .missingChecksum:
      return "This release has no checksum to verify. Please download it from the release page."
    case .checksumMismatch:
      return "The download did not match its published checksum and was deleted."
    case .downloadFailed(let error):
      return "Download failed: \(error.localizedDescription)"
    }
  }
}
