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

    /// Tag name with a leading "v" stripped.
    var version: String {
        tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName
    }

    var dmgAssetUrl: URL? {
        assets.first { $0.name.hasSuffix(".dmg") }?.browserDownloadUrl
    }

    /// Numeric-component compare; pre-release suffixes ("-beta", "-rc1") are
    /// ignored, so a suffixed release never counts as newer than its base.
    func isNewerThan(_ currentVersion: String) -> Bool {
        compareVersions(version, currentVersion) == .orderedDescending
    }

    /// Compare two version strings using semantic versioning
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

    /// Parse version string into array of integers
    private func parseVersion(_ version: String) -> [Int] {
        // Remove any suffixes like "-beta", "-rc1", etc.
        let cleanVersion = version.split(separator: "-")[0]

        return cleanVersion.split(separator: ".").compactMap { component in
            Int(component.filter { $0.isNumber })
        }
    }

    enum CodingKeys: String, CodingKey {
        case tagName, assets
        case htmlUrl = "html_url"
    }
}

nonisolated struct GitHubAsset: Codable, Equatable {
    let name: String
    let browserDownloadUrl: URL

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadUrl = "browser_download_url"
    }
}

/// Custom error type for update operations
nonisolated enum UpdateError: LocalizedError {
    case invalidResponse
    case noReleaseFound
    case noDMGAsset
    case downloadFailed(any Error)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Invalid response from GitHub API"
        case .noReleaseFound:
            return "No releases found"
        case .noDMGAsset:
            return "No DMG file found in release"
        case .downloadFailed(let error):
            return "Download failed: \(error.localizedDescription)"
        }
    }
}
