/*
 UpdateService.swift
 Phulcopy

 Service for handling app updates from GitHub releases
*/

import Foundation
import SwiftUI

class UpdateService: ObservableObject {
    // MARK: - Published Properties

    @Published var isCheckingForUpdates = false
    @Published var isDownloadingUpdate = false
    @Published var latestRelease: GitHubRelease?
    @Published var updateAvailable: Bool = false
    @Published var downloadProgress: Double = 0.0
    @Published var updateStatusMessage: String = ""

    // MARK: - Public Methods

    /// Publishes `latestRelease`/`updateAvailable`; throws on network/API failure.
    func checkForUpdates() async throws {
        await MainActor.run {
            isCheckingForUpdates = true
            updateStatusMessage = "Checking for updates..."
        }

        do {
            let release = try await fetchLatestRelease()
            let currentVersion = AppConstants.appVersion

            await MainActor.run {
                self.latestRelease = release
                self.updateAvailable = release.isNewerThan(currentVersion)
                self.isCheckingForUpdates = false

                if updateAvailable {
                    updateStatusMessage = "Version \(release.version) is available!"
                } else {
                    updateStatusMessage = "You're using the latest version."
                }
            }
        } catch {
            await MainActor.run {
                self.isCheckingForUpdates = false
                self.updateStatusMessage = "Failed to check for updates. Please check your internet connection."
            }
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

            await MainActor.run {
                isDownloadingUpdate = true
                downloadProgress = 0.0
                updateStatusMessage = "Downloading update..."
            }

            let tempDir = FileManager.default.temporaryDirectory
            let fileName = dmgUrl.lastPathComponent
            let destinationURL = tempDir.appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: destinationURL)
            try await downloadFile(from: dmgUrl, to: destinationURL)

            await MainActor.run {
                self.isDownloadingUpdate = false
                self.downloadProgress = 1.0
                self.updateStatusMessage = "Download complete!"
            }

            NSWorkspace.shared.open(destinationURL)

            await MainActor.run {
                self.updateStatusMessage = "DMG opened. Please drag the app to Applications."
            }
        } catch {
            await MainActor.run {
                self.isDownloadingUpdate = false
                self.updateStatusMessage = "Update failed: \(getUserFriendlyErrorMessage(for: error))"
            }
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
        let urlString = AppConstants.URLs.gitHubLatestReleaseAPI

        guard let url = URL(string: urlString) else {
            throw UpdateError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("\(AppConstants.appName)/\(AppConstants.appVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)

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

    /// Publishes `downloadProgress` in ~1% steps during the transfer.
    nonisolated private func downloadFile(from url: URL, to destinationURL: URL) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("\(AppConstants.appName)/\(AppConstants.appVersion)", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await URLSession.shared.bytes(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw UpdateError.downloadFailed(URLError(.badServerResponse))
        }

        let expectedBytes = httpResponse.expectedContentLength

        FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
        let fileHandle = try FileHandle(forWritingTo: destinationURL)

        defer {
            try? fileHandle.close()
        }

        // Stream the body byte-wise but bound the UI cost: accumulate into a
        // capacity-reused buffer, write to disk in chunks, and publish progress
        // only when it advances ~1% (or completes). The old loop published
        // `downloadProgress` — and made a MainActor hop — once per byte, freezing
        // the UI across a multi-MB download. (This SDK's AsyncBytes exposes no
        // buffered `next(_:)` overload, so iteration is per-UInt8; the freeze was
        // caused by the per-byte actor hop, which the throttle removes.)
        var totalBytes: Int64 = 0
        var lastReportedProgress: Double = 0
        var buffer = Data(capacity: AppConstants.Update.downloadBufferSize)

        for try await byte in bytes {
            buffer.append(byte)
            totalBytes += 1

            if buffer.count >= AppConstants.Update.downloadBufferSize {
                try fileHandle.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
            }

            if expectedBytes > 0 {
                let progress = Double(totalBytes) / Double(expectedBytes)
                if progress - lastReportedProgress >= 0.01 || progress >= 1.0 {
                    lastReportedProgress = progress
                    await MainActor.run { self.downloadProgress = progress }
                }
            }
        }

        if !buffer.isEmpty {
            try fileHandle.write(contentsOf: buffer)
        }

        try fileHandle.close()
    }

    /// Get user-friendly error message from system errors
    private func getUserFriendlyErrorMessage(for error: Error) -> String {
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
