/*
 UpdateService.swift

 Service for handling app updates from GitHub releases
*/

import Foundation
import SwiftUI

@MainActor
class UpdateService: ObservableObject {
    // MARK: - Published Properties

    @Published var isCheckingForUpdates = false
    @Published var isDownloadingUpdate = false
    @Published var latestRelease: GitHubRelease?
    @Published var updateAvailable: Bool = false
    @Published var updateStatusMessage: String = ""

    /// Constructed from AppDelegate's stored-property defaults; the class is
    /// main-actor for its whole lifecycle after that.
    nonisolated init() {}

    // MARK: - Public Methods

    /// Publishes `latestRelease`/`updateAvailable`; throws on network/API failure.
    func checkForUpdates() async throws {
        isCheckingForUpdates = true
        updateStatusMessage = "Checking for updates..."

        do {
            let release = try await fetchLatestRelease()

            latestRelease = release
            updateAvailable = release.isNewerThan(AppConstants.appVersion)
            isCheckingForUpdates = false

            if updateAvailable {
                updateStatusMessage = "Version \(release.version) is available!"
            } else {
                updateStatusMessage = "You're using the latest version."
            }
        } catch {
            isCheckingForUpdates = false
            updateStatusMessage = "Failed to check for updates. Please check your internet connection."
            throw error
        }
    }

    /// Download the latest DMG and open it — the only update-installation path.
    func downloadAndInstallUpdate() async {
        do {
            if latestRelease == nil {
                try await checkForUpdates()
            }

            guard let release = latestRelease else {
                throw UpdateError.noReleaseFound
            }
            guard let dmgUrl = release.dmgAssetUrl else {
                throw UpdateError.noDMGAsset
            }

            isDownloadingUpdate = true
            updateStatusMessage = "Downloading update..."

            let (fileURL, _) = try await URLSession.shared.download(from: dmgUrl)
            let destinationURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(dmgUrl.lastPathComponent)
            try? FileManager.default.removeItem(at: destinationURL)
            try FileManager.default.moveItem(at: fileURL, to: destinationURL)

            isDownloadingUpdate = false
            updateStatusMessage = "DMG opened. Please drag the app to Applications."
            NSWorkspace.shared.open(destinationURL)
        } catch {
            isDownloadingUpdate = false
            updateStatusMessage = "Update failed: \(error.localizedDescription)"
        }
    }

    func openReleasePage() {
        if let url = latestRelease?.htmlUrl {
            NSWorkspace.shared.open(URL(string: url)!)
        } else {
            NSWorkspace.shared.open(URL(string: AppConstants.URLs.gitHubLatestRelease)!)
        }
    }

    // MARK: - Private Methods

    private func fetchLatestRelease() async throws -> GitHubRelease {
        guard let url = URL(string: AppConstants.URLs.gitHubLatestReleaseAPI) else {
            throw UpdateError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("\(AppConstants.appName)/\(AppConstants.appVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw UpdateError.invalidResponse
        }

        do {
            return try JSONDecoder().decode(GitHubRelease.self, from: data)
        } catch {
            throw UpdateError.invalidResponse
        }
    }
}
