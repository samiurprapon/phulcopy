//
//  UpdateService.swift
//  Phulcopy
//
//  Service for handling app updates from GitHub releases
//

import Foundation
import SwiftUI

class UpdateService: ObservableObject {
    // MARK: - Published Properties

    @Published var isCheckingForUpdates = false
    @Published var isDownloadingUpdate = false
    @Published var latestRelease: GitHubRelease?
    @Published var updateAvailable: Bool = false
    @Published var errorMessage: String?
    @Published var downloadProgress: Double = 0.0
    @Published var downloadedFilePath: String?
    @Published var updateStatusMessage: String = ""

    // MARK: - Configuration

    // MARK: - Caching

    private var lastCheckDate: Date?
    private let checkInterval = AppConstants.Update.checkInterval

    // MARK: - Initialization

    init() {
        // Service ready for use
    }

    // MARK: - Public Methods

    /// Check for updates from GitHub Releases
    func checkForUpdates() async throws {
        await MainActor.run {
            isCheckingForUpdates = true
            errorMessage = nil
            updateStatusMessage = "Checking for updates..."
        }

        do {
            let release = try await fetchLatestRelease()
            let currentVersion = getCurrentVersion()

            await MainActor.run {
                self.latestRelease = release
                self.updateAvailable = release.isNewerThan(currentVersion)
                self.lastCheckDate = Date()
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
                self.errorMessage = getUserFriendlyErrorMessage(for: error)
                self.updateStatusMessage = "Failed to check for updates. Please check your internet connection."
            }
            throw error
        }
    }

    /// Download the latest DMG update
    func downloadUpdate() async throws {
        guard let release = latestRelease else {
            throw UpdateError.noReleaseFound
        }

        guard let dmgUrl = release.dmgAssetUrl else {
            throw UpdateError.noDMGAsset
        }

        await MainActor.run {
            isDownloadingUpdate = true
            downloadProgress = 0.0
            errorMessage = nil
            updateStatusMessage = "Downloading update..."
        }

        do {
            // Create temporary file path
            let tempDir = FileManager.default.temporaryDirectory
            let fileName = release.dmgAsset?.name ?? "\(AppConstants.appName)-\(release.version).dmg"
            let destinationURL = tempDir.appendingPathComponent(fileName)

            // Remove existing file if present
            try? FileManager.default.removeItem(at: destinationURL)

            // Download the file
            try await downloadFile(from: dmgUrl, to: destinationURL)

            await MainActor.run {
                self.downloadedFilePath = destinationURL.path
                self.isDownloadingUpdate = false
                self.downloadProgress = 1.0
                self.updateStatusMessage = "Download complete!"
            }
        } catch {
            await MainActor.run {
                self.isDownloadingUpdate = false
                self.errorMessage = getUserFriendlyErrorMessage(for: error)
                self.updateStatusMessage = "Download failed. Please check your connection."
            }
            throw error
        }
    }

    /// Install the downloaded update by opening the DMG
    func installUpdate() async throws {
        guard let filePath = downloadedFilePath else {
            throw UpdateError.installationFailed
        }

        await MainActor.run {
            updateStatusMessage = "Opening installer..."
        }

        // Open the DMG with NSWorkspace
        let url = URL(fileURLWithPath: filePath)
        NSWorkspace.shared.open(url)

        await MainActor.run {
            updateStatusMessage = "DMG opened. Please drag the app to Applications."
        }
    }

    /// Download and install update in one operation
    func downloadAndInstallUpdate() async {
        do {
            // First ensure we have checked for updates
            if latestRelease == nil {
                try await checkForUpdates()
            }

            // Download the update
            try await downloadUpdate()

            // Small delay to ensure file is ready
            try await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds

            // Open the DMG
            try await installUpdate()
        } catch {
            await MainActor.run {
                self.errorMessage = getUserFriendlyErrorMessage(for: error)
                self.updateStatusMessage = "Update failed: \(getUserFriendlyErrorMessage(for: error))"
            }
        }
    }

    /// Check if should automatically check for updates
    func shouldAutoCheck() -> Bool {
        guard let lastCheck = lastCheckDate else {
            return true
        }

        let timeSinceLastCheck = Date().timeIntervalSince(lastCheck)
        return timeSinceLastCheck >= checkInterval
    }

    /// Open the release page in browser
    func openReleasePage() {
        if let url = latestRelease?.htmlUrl {
            NSWorkspace.shared.open(URL(string: url)!)
        } else {
            NSWorkspace.shared.open(URL(string: AppConstants.URLs.gitHubLatestRelease)!)
        }
    }

    // MARK: - Private Methods

    /// Fetch the latest release from GitHub API
    private func fetchLatestRelease() async throws -> GitHubRelease {
        let urlString = AppConstants.URLs.gitHubLatestReleaseAPI

        guard let url = URL(string: urlString) else {
            throw UpdateError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("\(AppConstants.appName)/\(getCurrentVersion())", forHTTPHeaderField: "User-Agent")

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

    /// Download file from URL with progress reporting
    private func downloadFile(from url: URL, to destinationURL: URL) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("\(AppConstants.appName)/\(getCurrentVersion())", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await URLSession.shared.bytes(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw UpdateError.downloadFailed(URLError(.badServerResponse))
        }

        let expectedBytes = httpResponse.expectedContentLength

        // Create file at destination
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

        // Write remaining data
        if !buffer.isEmpty {
            try fileHandle.write(contentsOf: buffer)
        }

        try fileHandle.close()
    }

    /// Get the current app version
    private func getCurrentVersion() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    /// Clean up temporary download files
    func cleanupTempFiles() {
        guard let filePath = downloadedFilePath else { return }

        try? FileManager.default.removeItem(atPath: filePath)
        downloadedFilePath = nil
    }

    /// Get user-friendly error message from system errors
    private func getUserFriendlyErrorMessage(for error: Error) -> String {
        let nsError = error as NSError

        // Network errors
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

        // Update-specific errors
        if let updateError = error as? UpdateError {
            return updateError.errorDescription ?? "An unknown error occurred."
        }

        // Default error message
        return error.localizedDescription
    }
}
