//
//  GitHubRelease.swift
//  Phulcopy
//
//  GitHub Release model for update checking
//

import Foundation

struct GitHubRelease: Codable, Equatable {
    let url: String
    let htmlUrl: String
    let assetsUrl: String
    let uploadUrl: String
    let tarballUrl: String
    let zipballUrl: String
    let discussionUrl: String?
    let id: Int
    let nodeId: String
    let tagName: String
    let targetCommitish: String
    let name: String?
    let body: String?
    let draft: Bool
    let prerelease: Bool
    let createdAt: Date
    let publishedAt: Date?
    let author: GitHubUser
    let assets: [GitHubAsset]

    /// Extract version from tag (removes 'v' prefix if present)
    var version: String {
        tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName
    }

    /// Get the DMG asset URL if available
    var dmgAssetUrl: URL? {
        assets.first { $0.name.hasSuffix(".dmg") }?.browserDownloadUrl
    }

    /// Get the DMG asset if available
    var dmgAsset: GitHubAsset? {
        assets.first { $0.name.hasSuffix(".dmg") }
    }

    /// Check if this release is newer than the given version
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
        case url
        case htmlUrl = "html_url"
        case assetsUrl = "assets_url"
        case uploadUrl = "upload_url"
        case tarballUrl = "tarball_url"
        case zipballUrl = "zipball_url"
        case discussionUrl = "discussion_url"
        case id, nodeId, tagName, targetCommitish, name, body, draft, prerelease
        case createdAt = "created_at"
        case publishedAt = "published_at"
        case author, assets
    }
}

struct GitHubUser: Codable, Equatable {
    let login: String
    let id: Int
    let nodeId: String
    let avatarUrl: String
    let type: String
    let siteAdmin: Bool

    enum CodingKeys: String, CodingKey {
        case login, id, nodeId, type
        case avatarUrl = "avatar_url"
        case siteAdmin = "site_admin"
    }
}

struct GitHubAsset: Codable, Equatable {
    let url: String
    let id: Int
    let nodeId: String
    let name: String
    let label: String?
    let uploader: GitHubUser
    let contentType: String
    let state: String
    let size: Int
    let downloadCount: Int
    let createdAt: Date
    let updatedAt: Date
    let browserDownloadUrl: URL

    /// Human-readable file size
    var fileSizeString: String {
        ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }

    enum CodingKeys: String, CodingKey {
        case url, id, nodeId, name, label, uploader
        case contentType = "content_type"
        case state, size
        case downloadCount = "download_count"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case browserDownloadUrl = "browser_download_url"
    }
}

/// Custom error type for update operations
enum UpdateError: LocalizedError {
    case networkError(Error)
    case invalidResponse
    case noReleaseFound
    case noDMGAsset
    case downloadFailed(Error)
    case installationFailed

    var errorDescription: String? {
        switch self {
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .invalidResponse:
            return "Invalid response from GitHub API"
        case .noReleaseFound:
            return "No releases found"
        case .noDMGAsset:
            return "No DMG file found in release"
        case .downloadFailed(let error):
            return "Download failed: \(error.localizedDescription)"
        case .installationFailed:
            return "Failed to install update"
        }
    }
}
